# MAJ 3 Clics pour Mac

Met à jour macOS et les applis, contrôle la santé du Mac et le remet en forme, depuis une icône dans la barre des menus. [Nouveautés](CHANGELOG.md).

![La fenêtre de MAJ 3 Clics, avec des données fictives](docs/fenetre.png)

## Installer ou mettre à jour

Il faut macOS 26 ou plus récent. Dans le Terminal :

```bash
curl -fsSL https://raw.githubusercontent.com/BinaryRulez/MAJ-3-Clics/main/install.sh | bash
```

Pas de mot de passe à donner. L'ancienne version part à la corbeille, tes réglages restent.

### Sans le Terminal

L'appli n'est pas notariée par Apple : macOS la bloque à la première ouverture quand elle vient d'un navigateur.

1. Télécharge `MAJ-3-Clics-Mac.zip` depuis la [liste des versions](https://github.com/BinaryRulez/MAJ-3-Clics/releases) (celles dont le nom finit par « pour Mac ») et ouvre-le.
2. Glisse « MAJ 3 Clics » dans le dossier Applications, ouvre-la, ferme le message.
3. Va dans Réglages Système, Confidentialité et sécurité, puis clique en bas sur « Ouvrir quand même ».

### Ses propres mises à jour

MAJ 3 Clics cherche une nouvelle version de lui-même une fois par jour. Clique sur la notification pour l'installer, ou passe par le clic droit sur l'icône. Après une mise à jour, macOS peut redemander les autorisations « Gestion des apps » et « Accessibilité » : c'est normal pour une appli non notariée.

## Utiliser

1. Clique sur **Rechercher**, puis **Tout mettre à jour**. Pour n'en choisir que quelques-unes : **Tout désélectionner**, puis sélectionne-les. Pour relancer une recherche : **Rechercher à nouveau**.
2. Si une étape a besoin d'Apple (redémarrage, App Store), l'appli ouvre la bonne fenêtre et te dit où cliquer.

- **Santé** : batterie, disque, mémoire, sauvegarde, sécurité, plantages et services qui s'emballent.
- **Optimiser** : mémoire, caches, vieux installateurs, Spotlight. Chaque gain affiché est mesuré.
- Elle s'ouvre avec le Mac et cherche une fois par jour. Les deux se règlent dans l'onglet **Réglages**.
- ⌘Q ferme seulement la fenêtre. Pour quitter vraiment : clic droit sur l'icône, **Quitter complètement**.

## Ce qu'elle ne fait jamais

- Installer sans ton clic, ou fermer une appli de force.
- Voir ton mot de passe Mac : c'est macOS qui le demande.
- Remplacer une appli par celle d'un autre développeur : l'empreinte et la signature sont vérifiées avant l'échange. L'ancienne version va à la corbeille.

## Sources

- macOS et Apple : `softwareupdate`
- App Store : le bouton « Tout mettre à jour » de l'App Store
- Applications : le flux de chaque développeur (Sparkle), Homebrew s'il est installé, et le catalogue public de Homebrew

Journal : `~/Library/Logs/MAJ 3 Clics/journal.txt`.

## Désinstaller

Clic droit sur l'icône, **Quitter complètement**, puis glisse l'appli dans la corbeille.

## Compiler

Depuis ce dossier, avec les outils d'Apple (`xcode-select --install`) :

```bash
./compiler.sh          # build/MAJ 3 Clics.app
DEMO=1 ./compiler.sh   # avec des mises à jour fictives
```

Tests :

```bash
swiftc -swift-version 5 Sources/Core/*.swift Tests/main.swift -o /tmp/maj3-tests && /tmp/maj3-tests
```

Chercher sans rien installer (résultat en JSON, `MAJ3_ESSAI` écrit le journal à part) :

```bash
MAJ3_ESSAI=/tmp/maj3-essai "build/MAJ 3 Clics.app/Contents/MacOS/MAJ 3 Clics" --rapport
```

| Dossier | Contenu |
| --- | --- |
| `Sources/Core` | le moteur : recherche (`Providers`), remplacement vérifié d'une appli (`Replace`), santé, optimisation, mise à jour de l'appli elle-même (`SelfUpdate`) |
| `Sources/Mac` | les écrans en SwiftUI, la barre des menus, le suivi flottant |
| `Resources` | `Info.plist`, icône, fenêtre de mot de passe pour les installateurs |
| `Tests` | les essais automatiques |

Une nouvelle version (étiquette `mac-vX.Y.Z`) est publiée automatiquement quand `CFBundleShortVersionString` change dans `Resources/Info.plist` sur `main`. Augmente aussi `CFBundleVersion`. Les notes viennent de `CHANGELOG.md`.
