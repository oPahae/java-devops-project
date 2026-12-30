# Java DevOps sur EC2

Projet de soutenance pour une EC2 t3.small Ubuntu x86_64 à l’adresse 16.192.187.149. Depuis la racine du dépôt, suivre les étapes 1 à 8 puis [le guide de démonstration](docs/demo.md). Les commandes utilisent Bash sous Ubuntu 22.04 ou 24.04. Sous Windows, utiliser WSL pour les opérations sur le poste. Remplacer les valeurs demandées par `read`. Toutes les clés restent hors du dépôt.

## 1. Choisir les machines

| Emplacement | Travail | Accès |
|---|---|---|
| EC2, 2 vCPU, 2 Gio, 30 Gio | K3s mono-nœud, containerd, CoreDNS, Metrics Server, API Java, petit collecteur Python | SSH 22 uniquement depuis les IP d’administration et de CI |
| Hôte CI Linux x86_64 distinct | Docker Engine et Compose, Jenkins avec Maven, SonarQube Community, Prometheus, Grafana, k6 ponctuel | Interfaces liées à 127.0.0.1. Caddy optionnel pour le webhook HTTPS |
| Poste de confiance | Git, SSH, navigateur, tunnels | Aucune entrée requise |
| GitHub et Docker Hub | Sources et image publique par empreinte | Accès HTTPS sortant |

Prévoir un hôte CI dédié de 4 vCPU, 8 Gio minimum pour ce labo, de préférence 12 Gio, avec 35 Gio libres. Il peut s’agir d’une VM séparée. Pour une petite machine, arrêter la supervision pendant le build puis arrêter Jenkins et SonarQube pendant les essais. Le webhook ne déclenchera rien pendant leur arrêt. Un poste de 8 Gio exécutant aussi Windows et une VM peut être insuffisant. Avec la seule t3.small, la chaîne complète simultanée est déconseillée. Pour le webhook il faut une adresse HTTPS accessible depuis GitHub. Un réseau privé sans relais entrant permet le lancement manuel seulement.

K3s conserve les objets Kubernetes standard et fournit son propre moteur containerd. Docker construit les images sur la CI. Pas de second moteur sur EC2, de LoadBalancer, de NodePort ni d’Ingress. Traefik, ServiceLB et le provisionneur local sont désactivés à la première installation. Le Service ClusterIP répartit les connexions entre pods prêts. Une seule machine reste un point de défaillance.

Le [minimum K3s](https://docs.k3s.io/installation/requirements) est de 2 cœurs et 2 Go pour le serveur, hors charge applicative. Un pod Java demande 224 Mio et 100 mCPU, avec plafonds de 320 Mio et 600 mCPU. Le collecteur demande 24 Mio et peut atteindre 64 Mio. Le système, K3s et les pods système doivent aussi tenir en RAM. Le Deployment démarre par défaut avec un réplica. La mise à jour progressive peut en créer un deuxième. Le HPA est volontairement activé à part, de un à deux. Éviter tout push pendant les démonstrations. Prévoir 4 Gio côté cluster en cas de pression mémoire. Le contrôle MemAvailable réduit le risque sans garantir la capacité. Surveiller également les crédits CPU T3 et l’espace disque.

## 2. Créer les dépôts

Créer un dépôt GitHub vide `java-devops-project` sans README initial, et un dépôt **public** Docker Hub `java-devops` sous son compte personnel. Seul le JAR sera publié dans l’image. Cette procédure suppose que la publication du code compilé est acceptable. Pour un dépôt Docker privé il faudrait ajouter des imagePullSecrets. Les commandes suivantes se font dans le répertoire du ZIP sur le poste.

```bash
unzip java-devops-project.zip
cd java-devops-project
read -rp "Compte GitHub : " GH
git init -b main
git add .
git commit -m "Projet Java DevOps"
git remote add origin "https://github.com/$GH/java-devops-project.git"
git push -u origin main
```

S’authentifier avec son gestionnaire Git. Protéger main, contrôler les modifications de Jenkinsfile, interdire l’exécution de PR non approuvées. Jenkins accède au socket Docker, ce qui donne des privilèges équivalents à root sur la CI. Utiliser un hôte de labo dédié, un seul exécuteur, aucun projet tiers. Ce choix simplifie la démonstration et ne convient pas à un serveur partagé.

## 3. Préparer AWS depuis le poste

Vérifier dans EC2 l’AMI Ubuntu, le nom d’utilisateur ubuntu, le disque, l’adresse et la paire de clés. Autoriser TCP 22 dans le Security Group depuis son IP publique /32 et celle de la CI /32. Garder les sorties nécessaires à DNS, NTP et HTTPS. Fermer les accès publics à 6443, 8472/UDP, 10250, 8080, 8081, 9000, 9090, 9100 et 3000. Vérifier l’empreinte SSH ED25519 avec la console de confiance AWS avant de l’accepter. Réserver une IP stable ou mettre à jour Jenkinsfile, scripts/tunnel.sh et le fichier known_hosts après changement.

Depuis le dossier extrait, préparer une clé **dédiée au déploiement**. Laisser la phrase secrète vide pour cette clé limitée, stockée ensuite dans Jenkins Credentials. Ne jamais importer la clé d’administration EC2 dans Jenkins.

```bash
read -erp "Chemin absolu de la clé AWS : " PEM
chmod 600 "$PEM"
mkdir -p ~/.ssh
ssh-keygen -t ed25519 -f ~/.ssh/lab-ci -C labci
ssh -i "$PEM" -o HostKeyAlgorithms=ssh-ed25519 ubuntu@16.192.187.149 'free -h; df -h /; nproc'
ssh-keygen -F 16.192.187.149 -f ~/.ssh/known_hosts | grep ' ssh-ed25519 ' > ~/.ssh/lab-hosts
test -s ~/.ssh/lab-hosts
scp -i "$PEM" ~/.ssh/lab-ci.pub ubuntu@16.192.187.149:ci.pub
tar --exclude=.git --exclude=target --exclude=.env -czf - . | ssh -i "$PEM" ubuntu@16.192.187.149 'mkdir -p java-devops-project && tar xzf - -C java-devops-project'
ssh -i "$PEM" ubuntu@16.192.187.149
```

Sur l’EC2 dédiée, sans autre cluster préexistant, exécuter ensuite les commandes suivantes.

```bash
cd ~/java-devops-project
read -rp "Compte Docker Hub en minuscules : " DH
sudo bash scripts/ec2.sh "$DH/java-devops" "$HOME/ci.pub"
sudo k3s --version
sudo k3s kubectl get nodes
sudo k3s kubectl get pods -A
sudo k3s kubectl -n devops get secret upload
sudo k3s kubectl top nodes
```

Patienter une minute pour les métriques. Le script installe K3s depuis le canal stable si absent, réutilise le secret existant, prépare le collecteur et installe le lanceur SSH restreint. Le Secret `upload` est créé avec 32 octets aléatoires, clé `token`, via `kubectl create secret generic`. Aucun YAML contenant sa valeur n’est conservé. La clé publique donne uniquement droit à la commande forcée sur le compte labci. La commande privilégiée valide un digest SHA-256 et lit un dépôt fixé par root. Ne réutiliser aucune clé. Supprimer l’ancienne ligne authorized_keys lors d’une rotation. Une modification du manifeste applicatif ou du lanceur exige de recopier les fichiers concernés et de relancer ec2.sh. Les changements Java sont livrés automatiquement. L’API apparaît après le premier build.

## 4. Installer la CI sur le second hôte

Sur Ubuntu natif avec systemd, dans un répertoire accessible à Docker, utiliser le même dépôt. Pour un dépôt privé, configurer au préalable l’accès Git local.

```bash
sudo apt-get update
sudo apt-get install -y git
read -rp "Compte GitHub : " GH
git clone "https://github.com/$GH/java-devops-project.git"
cd java-devops-project
sudo bash scripts/ci.sh
sudo docker compose logs --tail=40 sonar
sudo docker compose exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
sudo grep '^GRAFANA_PASSWORD=' .env
sudo docker compose exec jenkins mvn -v
sudo docker compose exec jenkins docker version
```

Attendre le démarrage complet avant de lire le mot de passe initial. Le script vérifie la RAM, installe Docker CE si absent et ajuste les paramètres noyau de SonarQube. Il conserve les volumes et le mot de passe Grafana. Les tags de maintenance Jenkins LTS, SonarQube Community et Temurin évoluent. Pour figer une soutenance, garder les images validées et relever `sudo docker compose images`, `sudo docker image ls --digests` et `sudo k3s --version`. Éviter une reconstruction de la CI le jour même.

Si l’hôte est distant, depuis le poste ouvrir une session dédiée. Garder ce tunnel ouvert.

```bash
read -rp "Destination SSH de la CI (utilisateur@hôte) : " CI
ssh -N -L 8081:127.0.0.1:8081 -L 9000:127.0.0.1:9000 -L 9090:127.0.0.1:9090 -L 3000:127.0.0.1:3000 "$CI"
```

## 5. Configurer SonarQube et Jenkins

Ouvrir [SonarQube](http://127.0.0.1:9000). À la première connexion utiliser le compte administrateur initial de la distribution Community et changer immédiatement le mot de passe. Créer un projet local avec clé et nom `java-devops`, branche principale `main`, puis choisir la définition du nouveau code. Dans Quality Gates, associer Sonar way ou une copie avec une condition sur la couverture globale, par exemple échec en dessous de 70 %. Certaines conditions sur le nouveau code peuvent être ignorées sur un petit changement. Dans My Account → Security créer un jeton d’analyse du projet avec droit d’analyse et accès au statut du projet. Définir une expiration.

Le scanner Maven lit les paramètres transmis explicitement par le Jenkinsfile depuis `sonar-project.properties`. Il envoie les classes compilées et le XML JaCoCo au service `http://sonar:9000` sur le réseau Compose. Il attend la Quality Gate jusqu’à 300 secondes. Un refus, un délai dépassé ou une erreur scanner interrompt le pipeline avant Docker. Aucun webhook SonarQube supplémentaire ni plugin Jenkins Sonar n’est nécessaire ici. Le stockage H2 intégré convient au labo jetable. Prévoir PostgreSQL et des sauvegardes pour un usage durable.

Ouvrir [Jenkins](http://127.0.0.1:8081), déverrouiller, finaliser l’assistant et créer l’administrateur. Les plugins du Dockerfile sont préinstallés. Configurer un exécuteur sur le nœud intégré dans Manage Jenkins → Nodes. Dans Manage Jenkins → Credentials → System → Global credentials ajouter les éléments suivants. Les identifiants sont exacts.

| ID | Type | Valeur |
|---|---|---|
| `dockerhub` | Username with password | Compte Docker Hub en minuscules et jeton personnel Read & Write sans Delete |
| `sonar-token` | Secret text | Jeton du projet |
| `ec2-ci` | SSH Username with private key | Username `labci`, Enter directly, contenu de `~/.ssh/lab-ci` |
| `ec2-hosts` | Secret file | Fichier `~/.ssh/lab-hosts` vérifié |
| `github-read` | Username with password | Uniquement si GitHub privé, compte et jeton limité à Contents Read |
| `github-hook` | Secret text | Valeur aléatoire créée avec `openssl rand -hex 32`, à réutiliser côté GitHub |

## 6. Créer le pipeline

Jenkins → New Item → `java-devops` → Pipeline. Choisir Pipeline script from SCM, SCM Git, URL HTTPS exacte du dépôt terminé par `.git`, Credentials `github-read` si nécessaire, Branch Specifier `*/main`, Script Path `Jenkinsfile`. Enregistrer et lancer Build Now une fois pour enregistrer `githubPush()`. Vérifier la console et les rapports JUnit et JaCoCo. Le digest de l’image est archivé. Le dernier stage attend le rollout puis vérifie le digest, la disponibilité et le prix d’un devis. La commande de déploiement est limitée par SSH. Les échecs restent visibles pour permettre un diagnostic et un rollback manuel.

## 7. Brancher le webhook

Utiliser un sous-domaine dédié qui pointe vers l’hôte CI accessible depuis Internet. Ouvrir 80 et 443 vers Caddy sur cet hôte uniquement. Si un proxy HTTPS existe déjà, lui confier uniquement le POST sur `/github-webhook/` vers `http://127.0.0.1:8081/github-webhook/` et ignorer le profil hook. Ne pas exposer la console entière.

1. Dans Jenkins, Manage Jenkins → System → GitHub → Advanced → Shared secrets, ajouter `github-hook` et choisir SHA-256. Enregistrer.
2. Exécuter sur la CI les commandes ci-dessous en renseignant un nom DNS sans schéma ni chemin.
3. GitHub → dépôt → Settings → Webhooks → Add webhook. URL `https://VOTRE_DOMAINE/github-webhook/` avec le slash final, contenu `application/json`, même secret, SSL verification activée, Just the push event, Active.
4. Dans Recent Deliveries vérifier le ping puis un vrai push. Un ping seul ne lance pas de build. Le plugin recherche les changements du dépôt configuré.

```bash
read -rp "Nom DNS public du webhook : " DOMAIN
sudo sed -i '/^HOOK_DOMAIN=/d' .env
echo "HOOK_DOMAIN=$DOMAIN" | sudo tee -a .env
sudo docker compose --profile hook up -d hook
sudo docker compose logs --tail=30 hook
```

## 8. Vérifier puis présenter

Depuis le clone du poste, créer un vrai changement documentaire après un premier build réussi.

```bash
printf '\nValidation du webhook.\n' >> README.md
git add README.md
git commit -m "Validation du webhook GitHub"
git push origin main
git rev-parse HEAD
```

Comparer le SHA au build Jenkins, au tag Docker Hub `SHA-NUMERO` et l’empreinte archivée au Deployment. Une modification documentaire peut produire exactement le même digest si le JAR reste identique. Pour montrer une nouvelle révision, modifier un prix du catalogue CLOUD, sans toucher au cas de contrôle JAVA. Vérifier ensuite le nouveau tarif.

**Continuer avec [docs/demo.md](docs/demo.md)** pour les tunnels, les tests de charge, la panne, la mémoire, le rollback et le dépannage.

Références utiles : [K3s](https://docs.k3s.io/quick-start), [HPA](https://kubernetes.io/docs/tasks/run-application/horizontal-pod-autoscale/), [GitHub pour Jenkins](https://plugins.jenkins.io/github/), [Docker Ubuntu](https://docs.docker.com/engine/install/ubuntu/), [analyse Maven](https://docs.sonarsource.com/sonarqube-server/analyzing-source-code/scanners/sonarscanner-for-maven), [k6](https://grafana.com/docs/k6/latest/).

Voir aussi [les résultats des contrôles locaux](docs/validation.md).
