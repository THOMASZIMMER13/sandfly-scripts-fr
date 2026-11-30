# Scripts SandFly en français

Des scripts pour [SandFly](https://github.com/aaron-gh/SandFly), le lecteur d'écran Android.

## Ajouter ce dépôt dans SandFly

1. Réglages SandFly, puis **Scripts**, puis **Sources de scripts**.
2. **Ajouter une source**, saisir `github.com/THOMASZIMMER13/sandfly-scripts-fr`, puis **Ajouter**.
3. Choisir la source, puis un script, et l'installer.

Si un script a déjà été installé depuis un fichier, installez-le une fois depuis cette source :
ses réglages sont conservés, et SandFly saura ensuite où chercher ses mises à jour.

SandFly recherche les mises à jour une fois par jour. Pour le faire tout de suite :
**Scripts**, puis **Rechercher des mises à jour**. Une version qui demande de nouvelles
autorisations attend votre accord.

N'activez pas en même temps un script d'origine et sa version française.

## Les scripts

| Fichier | Application | État des essais |
| --- | --- | --- |
| `thomas.aquamail-fr.lua` | AquaMail | Vérifié sur des captures d'écran |
| `thomas.thunderbird-fr.lua` | Thunderbird | Simulation sur des captures d'écran |
| `thomas.fairemail-fr.lua` | FairEmail | Simulation seulement |
| `thomas.facebook-fr.lua` | Facebook | Simulation sur des captures d'écran |
| `thomas.google-messages-fr.lua` | Google Messages | Écran reconstitué seulement |
| `thomas.telephone-google-fr.lua` | Téléphone Google | Écran reconstitué seulement |
| `thomas.fermer-notifications-fr.lua` | Volet de notifications | Écran reconstitué seulement |
| `thomas.dump-ecran.lua` | Toutes : enregistre un dump de l'écran | Utilisé sur un téléphone |
| `whatsapp-messages-fr.lua` | WhatsApp | Simulation ; libellés français à vérifier |
| `youtube-actions-fr.lua` | YouTube | Chargement en simulation seulement |
| `keyboard-voice-gesture-fr.lua` | Dictée vocale du clavier | Chargement en simulation seulement |

Le script de dump demande l'autorisation **Java**, qui donne un accès très large. Un dump
contient tout ce qui est affiché à l'écran : évitez les écrans privés.

## Publier une mise à jour

Pour le responsable du dépôt, depuis son ordinateur :

1. Modifier le script dans son dossier de travail (`mes-scripts-fr` ou `communaute-fr`,
   voisins du dossier du dépôt).
2. Ouvrir `Publier.cmd`.

L'outil augmente le numéro de version si nécessaire, vérifie les fichiers, puis les envoie
sur la branche `main`. La syntaxe Lua n'est vérifiée que si le module Python `lupa` est
installé ; sinon l'outil prévient et demande une confirmation. Les correspondances entre
fichiers sont dans `outils/scripts.json`.

## Licence et crédits

Licence [Apache 2.0](LICENCE-Apache-2.0.txt). Voir les [crédits](CREDITS.md).
