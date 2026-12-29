#!/bin/sh
# Appelé par sudo quand un installateur demande le mot de passe. Rien n'est conservé.
exec /usr/bin/osascript -e 'text returned of (display dialog "Une mise à jour lancée par MAJ 3 Clics a besoin de ton mot de passe Mac." default answer "" with hidden answer with title "MAJ 3 Clics" buttons {"Annuler", "OK"} default button "OK" cancel button "Annuler")'
