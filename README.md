# MAJ 3 Clics

Met à jour ton ordinateur et ses applications en trois clics, depuis une petite icône. Une version pour Windows, une version pour Mac.

## Windows

Dans PowerShell :

```powershell
irm https://github.com/BinaryRulez/MAJ-3-Clics/releases/latest/download/install.ps1 | iex
```

Windows, pilotes et applications, plus un écran pour voir l'état de Windows Update, le bloquer ou le rétablir. [Mode d'emploi](windows/README.md) · [Nouveautés](windows/CHANGELOG.md)

![MAJ 3 Clics sur Windows, avec des données fictives](windows/docs/fenetre.png)

## Mac

Il faut macOS 26 ou plus récent. Dans le Terminal :

```bash
curl -fsSL https://raw.githubusercontent.com/BinaryRulez/MAJ-3-Clics/main/install.sh | bash
```

macOS, App Store et applications, plus la santé du Mac et son optimisation. [Mode d'emploi](mac/README.md) · [Nouveautés](mac/CHANGELOG.md)

![MAJ 3 Clics sur Mac, avec des données fictives](mac/docs/fenetre.png)

## Dans ce dépôt

- [`windows/`](windows) : code source de la version Windows (C#). Versions `vX.Y.Z`.
- [`mac/`](mac) : code source de la version Mac (Swift). Versions `mac-vX.Y.Z`.
- `install.ps1` et `install.sh` : installent ou mettent à jour la dernière version publiée.

Les deux applis sont indépendantes : chacune a ses versions, ses tests et ses nouveautés. Toutes les versions sont dans les [Releases](https://github.com/BinaryRulez/MAJ-3-Clics/releases).

Licence [MIT](LICENSE).
