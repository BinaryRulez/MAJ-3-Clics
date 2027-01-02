# Changelog, version Windows

## [3.12.0]

- Chaque ligne en échec a un bouton « Copier le détail » : programme, versions, erreur et journal de l'action, prêts à coller. Il existe aussi au clic droit, et avec Ctrl+C sur la ligne choisie.

## [3.11.0]

- Les noms et les messages trop longs passent sur deux lignes, au lieu de finir par des points de suspension.
- Ce qui ne tient toujours pas se lit en entier en laissant la souris dessus, dans toute la fenêtre, même sur une ligne ou un bouton grisé.

## [3.10.0]

- Pendant les mises à jour, les interrupteurs restent visibles mais montrent un cadenas, et chaque ligne dit si elle sera mise à jour, l'est en ce moment ou ne le sera pas. Tout se déverrouille à la fin.
- Les boutons qui ne servent pas pendant ce temps sont grisés, au lieu de disparaître ou de ne pas répondre.
- « Arrêter » laisse finir la mise à jour commencée et annule les suivantes. Le bouton affiche « Arrêt en cours… », avec l'explication juste en dessous. Ce qui reste est prêt à être relancé.
- Une mise à jour ratée retrouve son interrupteur, pour réessayer sans refaire une recherche.

## [3.9.0]

- L'appli reste utilisable pendant une désinstallation. Seule la ligne du programme est grisée, et il sort des mises à jour choisies.
- Tu peux demander plusieurs désinstallations : elles se font l'une après l'autre. Une mise à jour lancée pendant ce temps attend son tour.
- Désinstaller Logi Options+ n'affiche plus une fausse erreur. Son désinstalleur travaille environ deux minutes sans fenêtre : l'appli attend maintenant qu'il ait fini avant de vérifier.

## [3.8.0]

- Clic droit sur une application de la liste, puis « Désinstaller… » : retire un programme dont tu n'as plus besoin, au lieu de le mettre à jour.
- L'appli lance le désinstalleur officiel, sans fenêtre quand il le permet, puis vérifie que le programme est bien parti. Sinon, la ligne reste et dit pourquoi.
- Avertissement plus fort pour les composants partagés, comme Visual C++ ou .NET. Les pilotes, le BIOS et les mises à jour de Windows ne se désinstallent pas ici.

## [3.7.0]

- Un bouton « Tout désactiver » en haut de chaque colonne. Il devient « Tout activer » quand plus rien n'est activé dans la colonne.
- « Tout activer » demande confirmation avant d'ajouter une mise à jour du BIOS.
- Quand rien n'est activé, l'appli le dit, au lieu d'annoncer que tout est à jour.

## [3.6.0]

- Deux colonnes : les applis et les pilotes à gauche, les mises à jour de Windows à droite.
- Le bouton « Réglages Windows Update », en haut de la colonne Windows, ouvre ses réglages dans une troisième colonne. Le clic droit sur l'icône les ouvre au même endroit.
- La fenêtre se règle en hauteur : tire son bord du bas ou du haut. L'appli retient la hauteur choisie.

## [3.5.0]

- L'écran « Windows Update » montre maintenant l'état de tout ce dont Windows a besoin pour se mettre à jour, et pas seulement ce qui bloque : services, réglages, tâches, fichiers, réseau, espace disque et redémarrage en attente.
- Chaque élément a son bouton pour le bloquer ou le rétablir seul. « Tout bloquer » et « Tout rétablir » restent là.
- « Tout rétablir » répare aussi les services dont un autre outil a retiré les droits de modification. Avant, ils restaient désactivés sans que l'appli le dise.
- Après un changement, l'appli relit l'état et annonce ce qui a résisté.
- Nouveaux contrôles : dossier des téléchargements remplacé ou verrouillé, serveur de Microsoft détourné, Windows Installer.
- Cet écran remplace celui de DesertEagle.

## [3.4.0]

- Les mises à jour marchent comme dans les autres utilitaires BinaryRulez. Quand il y en a une, un clic sur la notification l'installe.
- Pas eu le temps de cliquer ? « Installer la mise à jour x.y.z de MAJ 3 Clics » reste dans le menu du clic droit, à côté de « Rechercher une mise à jour de MAJ 3 Clics ».
- Si la mise à jour a été retirée entre-temps, un message le dit et l'entrée disparaît du menu.

## [3.3.0]

- Nouvel écran « Windows Update », par clic droit sur l'icône : il montre ce qui bloque Windows Update, réactive tout, ou désactive tout.
- Il reconnaît les services désactivés ou verrouillés, les stratégies, la pause, les tâches planifiées, les fichiers renommés, le fichier hosts et le pare-feu.
- Une recherche dit clairement quand Windows Update est bloqué.

## [3.2.0]

- Installation en une ligne dans PowerShell.
- MAJ 3 Clics cherche une fois par jour une nouvelle version de lui-même et propose de l'installer. Recherche à la demande et réglage dans le menu de l'icône.
- L'appli s'ouvre aussi après une installation lancée depuis un compte déjà administrateur.
- Éditeur affiché par Windows : BinaryRulez. Licence MIT.

## [3.1.0]

- Nouveau bouton « Rechercher à nouveau » : il apparaît sous le grand bouton quand des mises à jour sont prêtes, et après une installation qui demande un redémarrage.
- Une nouvelle recherche ne fait plus oublier qu'un redémarrage est attendu.
- Menu de l'icône : « Tout mettre à jour » est disponible dès la première recherche.
