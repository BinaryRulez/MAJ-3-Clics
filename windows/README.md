# MAJ 3 Clics pour Windows

Met à jour Windows, les pilotes et les applications d'un PC, depuis une icône près de l'horloge. [Nouveautés](CHANGELOG.md).

![La fenêtre de MAJ 3 Clics, avec des données fictives](docs/fenetre.png)

## Installer ou mettre à jour

Dans PowerShell :

```powershell
irm https://github.com/BinaryRulez/MAJ-3-Clics/releases/latest/download/install.ps1 | iex
```

Ou télécharge `MAJ-3-Clics.exe` depuis la [dernière version](https://github.com/BinaryRulez/MAJ-3-Clics/releases/latest) et ouvre-le. Réponds « Oui » à Windows : l'appli s'installe et s'ouvre près de l'horloge.

MAJ 3 Clics cherche ensuite une nouvelle version de lui-même une fois par jour et propose de l'installer. Clic droit sur l'icône pour la chercher tout de suite ou désactiver cette recherche.

## Utiliser

1. Clique sur **Rechercher**, puis **Tout mettre à jour**.
2. Clique sur **Redémarrer le PC** si le bouton le propose.

**Arrêter** laisse finir la mise à jour commencée, puis annule les suivantes.

Pour relancer une recherche après un premier scan : **Rechercher à nouveau**.

Les applis et les pilotes sont à gauche, les mises à jour de Windows à droite. **Tout désactiver**, en haut d'une colonne, permet de n'en choisir que quelques-unes ensuite. Tire le bord du bas ou du haut pour changer la hauteur de la fenêtre.

Windows ne redemande plus « Oui » ensuite : l'appli est dans Program Files et se lance par une tâche planifiée avec les droits administrateur.
Elle démarre avec Windows, cherche une fois par jour et prévient. Elle n'installe jamais seule.

## Désinstaller un programme

Clic droit sur une application de la liste, puis **Désinstaller…**. L'appli demande confirmation, lance le désinstalleur officiel et vérifie que le programme est bien parti. S'il ouvre sa propre fenêtre, suis-la. Pendant ce temps, la ligne est grisée et le reste de l'appli continue de marcher.

Seules les applications trouvées par winget sont concernées. Il n'y a pas de retour en arrière, et certains réglages ou dossiers du programme peuvent rester.

## Bloquer ou rétablir Windows Update

Clique sur **Réglages** dans la colonne Windows, ou clic droit sur l'icône puis **Windows Update…** : une troisième colonne montre l'état de tout ce dont Windows Update a besoin. Chaque élément a son bouton **Bloquer** ou **Rétablir**.
- **Tout rétablir** remet les services, stratégies, tâches et fichiers d'origine, même si un autre outil les a changés. Chaque ancienne valeur est notée dans le journal. Un serveur de mise à jour d'entreprise (WSUS) est retiré aussi : ne t'en sers pas sur un PC géré par ton employeur.
- **Tout bloquer** arrête les services de Windows Update et interdit les mises à jour, sécurité comprise. Le Microsoft Store peut aussi cesser d'installer des applications.

En ligne de commande, en administrateur : `MAJ-3-Clics.exe --windows-update on`, `off` ou `status`. Avec `--only wuauserv,tasks`, `on` et `off` ne touchent que ces éléments.

## Sources
- Windows et pilotes : Windows Update
- NVIDIA : nvidia.com, signature vérifiée
- Intel graphique, Wi-Fi et Bluetooth : intel.com, empreinte et signature vérifiées
- Applications : winget et Microsoft Store

## Au choix, désactivés d'office
- BIOS
- Bluetooth Intel avant la version 24.50, dont l'installeur ouvre une fenêtre
- Nouvelle version de Windows et mises à jour facultatives

En cas d'échec, **Copier le détail** sur la ligne donne de quoi comprendre la panne. Ton nom de session Windows y est masqué dans les chemins.

Journal : `C:\ProgramData\MAJ-3-Clics\journal.txt`. Désinstallation : Paramètres, Applications.

## Compiler

Depuis ce dossier : `dotnet build src -c Release` (cible .NET Framework 4.8). `-p:Demo=1` : données fictives.

Tests : `dotnet run --project tests`.

Une nouvelle version (étiquette `vX.Y.Z`) est publiée automatiquement quand `<Version>` change dans `src/Maj3Clics.csproj` sur `main`. Ses notes viennent de `CHANGELOG.md`.
