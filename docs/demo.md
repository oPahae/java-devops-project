# Démonstration et exploitation

Partir du premier déploiement réussi décrit dans le README. Les terminaux EC2 et CI se placent dans `~/java-devops-project`. Ne pas cumuler charge, panne, nouvelle livraison et expérience mémoire. Garder un terminal de supervision ouvert.

## API et tests locaux

L’application Java 21 avec Spring Boot 3.5.16 expose un catalogue en mémoire identique dans chaque réplica. Le contrôleur Api traite HTTP, Pricing calcule les devis et Catalog fournit les prix en centimes de dirham. JAVA vaut 12000, CLOUD 18000. La quantité autorisée va de 1 à 100. Dès 10 unités, la réduction de 10 % s’applique à tout le panier. Un code inconnu renvoie 404 et une quantité invalide 400. Aucune base de données ni session à synchroniser.

Sur un poste avec Maven 3.9, JDK 21, curl, OpenSSL et Bash, exécuter le contrôle local avant les tunnels, port 18080 libre.

```bash
mvn -B clean verify
bash scripts/smoke.sh
docker build -f docker/Dockerfile -t java-devops:local .
docker run --rm --memory=320m --cpus=0.6 --read-only --tmpfs /tmp:rw,size=48m -p 127.0.0.1:18080:8080 java-devops:local
```

Le script smoke lance puis arrête le JAR avec les options de l’image. L’upload est désactivé si LAB_UPLOAD_TOKEN manque. Le conteneur manuel ci-dessus sert aux lectures. Les tests paramétrés contrôlent les seuils avec un mock du catalogue. MockMvc vérifie les routes et l’authentification de l’upload. JaCoCo produit `target/site/jacoco/index.html` et `jacoco.xml`. Jenkins archive le dossier et affiche les résultats Surefire. La JVM réserve aussi de la mémoire native, du métaspace et des piles en plus des 112 Mio de tas.

## Relier la supervision

Depuis le poste qui détient la clé AWS, dans le clone du dépôt, ouvrir un nouveau terminal et garder le processus actif. L’empreinte du serveur doit déjà être connue.

```bash
read -erp "Chemin absolu de la clé EC2 : " PEM
bash scripts/tunnel.sh "$PEM"
```

Ce tunnel relie 18080 au Service Java et 19100 au collecteur dans le cluster. Si le poste est aussi la CI, passer directement aux vérifications. Si la CI est distante, ouvrir en plus sur le poste ce second tunnel SSH en sens inverse vers la boucle locale de la CI. Le serveur SSH de la CI doit permettre les transferts, avec GatewayPorts désactivé.

```bash
read -rp "Destination SSH de la CI : " CI
ssh -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -R 127.0.0.1:19100:127.0.0.1:19100 -R 127.0.0.1:18080:127.0.0.1:18080 "$CI"
```

Sur la CI, vérifier les points suivants.

```bash
curl -fsS http://127.0.0.1:18080/actuator/health/readiness
curl -fsS 'http://127.0.0.1:18080/api/quote?code=JAVA&quantity=10'
curl -fsS http://127.0.0.1:19100/metrics | grep '^lab_'
curl -fsS http://127.0.0.1:9090/api/v1/targets
```

Attendre deux collectes au minimum. [Prometheus](http://127.0.0.1:9090/targets) doit montrer la cible UP. Ouvrir [Grafana](http://127.0.0.1:3000) avec admin et la valeur générée dans .env. Dans Dashboards choisir **Java DevOps • K3s**. Le fichier `monitoring/grafana/dashboard.json` peut aussi être importé avec la source d’UID labprom.

Le collecteur a uniquement le droit de lister les pods du namespace et leurs métriques. Il relève CPU et RAM par pod depuis Metrics Server et interroge chaque pod prêt sur Actuator. Il ajoute le nom du pod aux séries JVM et HTTP. Le nombre de pods peut inclure les pods en terminaison. La disponibilité correspond à au moins un pod prêt, complétée par les indicateurs de collecte et les tests HTTP k6. Ce n’est pas une mesure externe de SLA. Si le tunnel tombe, les panneaux n’indiquent plus fidèlement l’état du service. La latence p95 est calculée sur les histogrammes HTTP de l’API sur deux minutes, avec du trafic. La rétention Prometheus est de deux jours.

## Scénario 1 — Livraison et blocages

1. Montrer une livraison réussie et les preuves GitHub, Jenkins, SonarQube et Docker Hub.
2. Sur un dépôt de labo, faire échouer temporairement une assertion, pousser, constater l’arrêt au stage JUnit et l’absence de nouvelle image. Annuler le commit avec `git revert --no-edit HEAD` puis `git push`.
3. Pour tester le blocage qualité, associer temporairement au seul projet une Quality Gate personnalisée imposant une couverture globale de 100 %. Relancer le job, montrer le statut ERROR et l’absence de publication. Restaurer la Gate initiale puis relancer.
4. Sur EC2 vérifier le déploiement, les événements et l’historique.

```bash
sudo k3s kubectl -n devops get deploy,rs,pods,svc -o wide
sudo k3s kubectl -n devops get deploy java-devops -o jsonpath='{.spec.template.spec.containers[0].image}'
sudo k3s kubectl -n devops rollout history deploy/java-devops
sudo k3s kubectl -n devops get events --sort-by=.metadata.creationTimestamp
```

Pour revenir à la version précédente, disposer de deux révisions différentes et s’assurer qu’aucune livraison n’est en cours. Le rollback restaure le modèle de pod, pas les ConfigMaps et Secrets indépendants. Répercuter ensuite la correction dans Git.

```bash
sudo bash scripts/demo.sh reset
sudo k3s kubectl -n devops rollout undo deployment/java-devops
sudo k3s kubectl -n devops rollout status deployment/java-devops --timeout=330s
```

## Scénario 2 — Auto-healing

Sur EC2, regarder les pods dans un terminal et exécuter le second bloc dans un autre.

```bash
sudo k3s kubectl -n devops get pods -w
```

```bash
sudo bash scripts/demo.sh heal
sudo k3s kubectl -n devops logs deployment/java-devops --previous --tail=20
```

Le script arrête un unique conteneur de l’application via le runtime K3s et attend un nouvel identifiant puis Ready. Le nom du pod reste le même et RESTARTS augmente. Le kubelet applique la politique Always. La liveness couvre également un processus bloqué, la readiness le retire du trafic et la startup probe protège le démarrage. Avec un seul réplica, une interruption est normale. Pour montrer la recréation d’un pod par le ReplicaSet sur EC2, exécuter séparément ces commandes.

```bash
POD=$(sudo k3s kubectl -n devops get pod -l app=java-devops -o jsonpath='{.items[0].metadata.name}')
sudo k3s kubectl -n devops delete pod "$POD"
sudo k3s kubectl -n devops rollout status deploy/java-devops
```

## Scénario 3 — Autoscaling

Sur EC2, après stabilisation, lancer les contrôles et le HPA. S’il manque de la mémoire, augmenter la capacité ou reporter. Ne pas forcer le test.

```bash
free -h
sudo k3s kubectl top nodes
sudo bash scripts/demo.sh scale
watch -n 5 'sudo k3s kubectl -n devops get hpa,pods; sudo k3s kubectl -n devops top pods; free -h'
```

Sur la CI, après vérification que 18080 mène bien à ce laboratoire, exécuter k6 à travers le tunnel.

```bash
curl -fsS 'http://127.0.0.1:18080/api/quote?code=JAVA&quantity=10'
sudo docker run --rm -i --network host grafana/k6:1.3.0 run - < load-testing/load.js
```

Durée 3 minutes, 12 utilisateurs virtuels maximum, cible fixe locale, 60 requêtes/s maximum et aucune redirection. Le seuil d’erreurs est de 5 % avec interruption anticipée après le délai initial. Objectif p95 inférieur à 1,5 s. La latence inclut les tunnels. Observer CPU, débit, p95 et nombre de pods. Le HPA compare l’utilisation CPU moyenne à 50 % de la demande de 100 mCPU. Si la moyenne reste sous le seuil, aucune création n’est attendue. La descente prend au moins la fenêtre de stabilisation de 90 s après la fin des recommandations hautes. En cas de charge insuffisante, examiner `kubectl describe hpa` et présenter un changement manuel de réplica en le distinguant du HPA. Ne pas augmenter massivement la charge.

Après observation, Ctrl+C dans watch puis désactiver le HPA sur EC2.

```bash
sudo k3s kubectl -n devops describe hpa java-devops
sudo bash scripts/demo.sh reset
```

## Scénario 4 — Upload et mémoire

Sur EC2, vérifier la limite usuelle avec un fichier sans données personnelles. Le jeton ne passe pas dans les arguments de curl.

```bash
ip=$(sudo k3s kubectl -n devops get service java-devops -o jsonpath='{.spec.clusterIP}')
file=$(mktemp)
truncate -s 1M "$file"
token=$(sudo k3s kubectl -n devops get secret upload -o jsonpath='{.data.token}' | base64 -d)
printf 'X-Upload-Token: %s\n' "$token" | curl -sS -H @- -F "file=@$file" "http://$ip:8080/api/upload"
unset token
rm -f "$file"
```

L’application lit le flux puis le jette. Le parseur multipart utilise le disque temporaire et limite un fichier à 2 Mio. Le jeton est vérifié par le contrôleur après parsing. Garder ce service privé.

L’expérience suivante est **facultative** et provoque volontairement un dépassement de la limite du conteneur. Préférer un nœud de test de 4 Gio si l’EC2 est très chargée. Vérifier le contexte K3s, garder les autres essais arrêtés et ne pas lancer de build.

```bash
sudo bash scripts/demo.sh reset
free -h
sudo bash scripts/demo.sh oom
sudo k3s kubectl -n devops get pods
```

Le pod upload-lab sans Service écoute sur sa boucle locale et utilise la même image. Un unique fichier creux de 350 Mio transite par port-forward vers le volume tmpfs monté sur /tmp. Le stockage en mémoire est imputé au cgroup, limité à 320 Mio. La limite multipart de ce seul pod est 380 Mio. L’expérience vise OOMKilled au niveau du noyau, distinct d’une exception Java OutOfMemoryError. La coupure de curl est attendue mais ne constitue pas une preuve. Le script vérifie le motif Kubernetes et affiche le diagnostic en cas d’échec. Le résultat dépend des cgroups, du swap et de la pression mémoire. Le pod ne redémarre pas et a une échéance de 300 s. Le script demande sa suppression à la sortie. Après une interruption brutale, nettoyer avec `sudo k3s kubectl -n devops delete pod upload-lab --ignore-not-found`.

## Dépannage

| Symptôme | Vérification et action |
|---|---|
| Node MemoryPressure, Pending | `free -h`, `sudo k3s kubectl describe node`, arrêter les essais et revenir à un réplica. Augmenter la RAM si nécessaire. |
| K3s absent ou API indisponible | `sudo journalctl -u k3s -n 80`, vérifier DNS, sorties HTTPS, pare-feu local et routage des plages pods/services. Ne pas publier le réseau interne. |
| ImagePullBackOff | `sudo k3s kubectl -n devops describe pod NOM`, contrôler visibilité du dépôt Docker Hub, quota, digest, compte et architecture amd64. |
| Jenkins refuse Docker | Vérifier le socket et son groupe. Relancer ci.sh après changement de groupe, puis vérifier `sudo docker compose exec jenkins id`. |
| Échec SSH | Vérifier IP source CI autorisée, clé dédiée, utilisateur labci, permissions, empreinte et `sudo journalctl -u ssh -n 50`. Ne pas désactiver StrictHostKeyChecking. |
| Webhook 404 ou 403 | Vérifier slash final, méthode POST, certificats et secret partagé. Vérifier Recent Deliveries, URL SCM et premier build manuel. |
| SonarQube indisponible | `sudo docker compose logs --tail=100 sonar`, `sysctl vm.max_map_count`, RAM et jeton. L’adresse interne est sonar:9000. |
| HPA unknown | Attendre les premières mesures, `sudo k3s kubectl top pods -n devops`, vérifier Metrics Server et les CPU requests. |
| Grafana vide | Vérifier les deux tunnels, `curl -fsS http://127.0.0.1:19100/metrics` sur CI, puis Targets et période Grafana. Relancer tunnel.sh après recréation des Services. |
| Build Java trop lent | Le premier build télécharge le cache Maven. Vérifier la résolution DNS et l’accès à Maven Central. |
| Disque saturé | `df -h`, `sudo k3s crictl images` sur EC2, `sudo docker system df` côté CI. Conserver les images de rollback. |

Pour séparer les phases sur la CI, exécuter au besoin `sudo docker compose stop grafana prometheus` pendant le build, puis `sudo docker compose stop jenkins sonar` et `sudo docker compose start grafana prometheus` pour la soutenance. Rétablir avec `sudo docker compose up -d`. À la fin, fermer les tunnels, désactiver le webhook dans GitHub et arrêter la pile avec `sudo docker compose --profile hook down`. Les volumes sont conservés. Révoquer les jetons devenus inutiles et fermer les règles publiques de la CI.
