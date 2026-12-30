# Vérifications avant livraison

Exécution locale sous Linux x86_64, OpenJDK 21.0.13.1 et Maven 3.9.11. Les dépendances Maven ont été récupérées à travers un cache temporaire dans l’environnement de validation. Aucun proxy n’est imposé au projet.

| Contrôle | Observation |
|---|---|
| Maven clean verify | Succès. 6 cas PricingTest et 3 cas ApiTest, aucun échec, aucune erreur et aucun test ignoré |
| Séquence Jenkins reproduite localement | clean compile, test puis -DskipTests verify réussis. Le fichier de couverture a été conservé entre les phases |
| JaCoCo 0.8.13 | 25 lignes sur 27 et 9 branches sur 10 couvertes. Mesure locale indépendante du calcul SonarQube |
| JAR avec options mémoire Docker | Devis JAVA pour 10 unités à 108000 centimes. Upload 1024 octets accepté. Upload 2300 Kio refusé avec HTTP 413. Histogrammes HTTP et mémoire JVM présents |
| k6 1.3.0 | Exécution locale raccourcie à 15 secondes. 195 contrôles réussis sur 195, aucune requête échouée, p95 de 10,71 ms. Mesure hors AWS et hors conteneur |
| Kubeconform strict | 11 objets validés sur le schéma Kubernetes 1.34.0. Les références IMAGE_REF sont remplacées au déploiement. Secret et ConfigMap du collecteur générés sur place |
| Compose, Caddy et scripts | Validation Compose avec profil hook, Caddy validate, syntaxe Bash et ShellCheck au seuil warning. Analyse syntaxique Groovy du Jenkinsfile |
| Supervision | promtool valide la configuration, les 12 expressions PromQL et le format des séries du collecteur sur des mesures Actuator réelles avec deux pods simulés |
| Images | Les dix références de tags des images utilisées ont répondu dans le catalogue Docker Hub. Cela ne vérifie pas leur exécution |

Le moteur Docker et un cluster K3s n’étaient pas disponibles pour cette validation. La chaîne distante n’a pas été lancée. Restent à effectuer sur l’infrastructure réelle la construction des images et leur publication, l’installation, le déclenchement par GitHub, le passage de la Quality Gate, les connexions SSH, le déploiement, le rendu Grafana, le scénario de charge complet, le HPA, la reprise, le rollback et l’expérience OOMKilled. Les mesures locales ne prédisent pas les performances de la t3.small.
