#!/bin/bash
# TP DNS - groupe 17 - ns1, partie 5 : modifie la zone et augmente le serial
# Ajoute la machine fictive "nouveau". A lancer sur ns1 : sudo bash ns1-propagation.sh
set -e

[ "$(id -u)" -eq 0 ] || { echo "Lance ce script avec sudo."; exit 1; }
[ "$(hostname)" = ns1 ] || { echo "Cette machine s'appelle $(hostname), pas ns1."; exit 1; }

zone=/etc/bind/zones/db.groupe17.lab
ancien=$(grep -oE '[0-9]{10}' $zone | head -1)
nouveau=$((ancien + 1))

grep -q '^nouveau ' $zone || echo 'nouveau IN  A       192.168.17.30' >> $zone
# Sans cette ligne, ns2 croirait que rien n'a changé.
sed -i "0,/$ancien/s//$nouveau/" $zone

named-checkzone groupe17.lab $zone
rndc reload groupe17.lab
sleep 4

echo "serial : $ancien -> $nouveau"
for serveur in 192.168.17.10 192.168.17.11; do
    echo "$serveur : serial $(dig @$serveur groupe17.lab SOA +short | cut -d' ' -f3), nouveau -> $(dig @$serveur nouveau.groupe17.lab +short)"
done
