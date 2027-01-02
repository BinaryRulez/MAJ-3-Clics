# Changelog, version Mac

## [1.5.5]

- Google Chrome ne s'arrête plus sur « Signature invalide ». Son fichier contient des marques du Finder que macOS refuse dans une appli signée : elles sont retirées de la copie, puis la signature est contrôlée aussi strictement qu'avant.
- Le contrôle porte maintenant sur la copie installée, et non plus sur le téléchargement.

## [1.5.4]

- Une mise à jour en échec a un bouton « Copier le détail », dans la liste et dans l'historique de l'onglet Activité. Le texte copié contient la raison, les versions, l'adresse du fichier et le journal de cette mise à jour, sans le nom de ton compte.

## [1.5.3]

- Google Chrome, et les autres applis livrées dans le même format d'image disque, ne s'arrêtent plus sur « Archive illisible ».
- Quand un téléchargement ne s'ouvre pas, le message dit que rien n'a été changé et quoi faire. La raison exacte est dans le journal.

## [1.5.2]

- Les noms longs s'affichent en entier dans la liste, sur plusieurs lignes s'il le faut.
- Un texte coupé, en haut de la fenêtre ou dans le suivi flottant, s'affiche en entier quand la souris passe dessus.

## [1.5.1]

- Le bouton « Mettre à jour les éléments sélectionnés » s'affiche en entier.
- Nouveau bouton « Rechercher à nouveau » en haut de la liste. Il n'y avait qu'une petite flèche dans le coin de la fenêtre.

## [1.5.0]

- Nouveau bouton en haut de la liste : « Tout désélectionner », qui devient « Tout sélectionner » quand plus rien n'est sélectionné.
- Quand tout n'est pas sélectionné, le bouton principal s'appelle « Mettre à jour les éléments sélectionnés ».
- L'appli n'annonce plus « Ton Mac est à jour » quand il reste des mises à jour non sélectionnées.

## [1.4.0]

Première version publiée sur GitHub.

- MAJ 3 Clics cherche une fois par jour une nouvelle version de lui-même. Quand il y en a une, un clic sur la notification l'installe, puis l'appli se rouvre toute seule.
- Pas eu le temps de cliquer ? « Installer la mise à jour x.y.z de MAJ 3 Clics » reste dans le menu de l'icône, à côté de « Rechercher une mise à jour de MAJ 3 Clics ». Les deux sont aussi dans l'onglet Réglages.
- Installation et mise à jour en une ligne dans le Terminal, sans les outils de développement d'Apple.
- La même appli contient les versions pour puce Apple et pour Intel.
