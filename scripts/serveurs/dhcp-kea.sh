#!/bin/bash
# TP DNS - groupe 17 - dhcp (192.168.17.5), partie 4 : Kea distribue l'adresse, les DNS et le domaine
# A lancer sur la VM dhcp : sudo bash dhcp-kea.sh
set -e

[ "$(id -u)" -eq 0 ] || { echo "Lance ce script avec sudo."; exit 1; }
[ "$(hostname)" = dhcp ] || { echo "Cette machine s'appelle $(hostname), pas dhcp."; exit 1; }

# Kea n'écoute que sur la carte du réseau du TP : la box de la maison n'est pas concernée.
carte=$(ip -o -4 addr show | awk '$4 ~ /^192\.168\.17\.5\// {print $2; exit}')
[ -n "$carte" ] || { echo "Adresse 192.168.17.5 absente : ZeroTier est-il connecté ?"; exit 1; }
echo "Carte du réseau du TP : $carte"

if ! command -v kea-dhcp4 >/dev/null; then
    echo "== Installation de Kea"
    apt-get clean
    libre=$(df --output=avail -m / | tail -1 | tr -d ' ')
    echo "$libre Mo libres"
    [ "$libre" -ge 300 ] || { echo "Pas assez de place : il faut au moins 300 Mo."; exit 1; }
    apt-get update
    apt-get install -y kea-dhcp4-server
    apt-get clean
fi

conf=/etc/kea/kea-dhcp4.conf
[ ! -e $conf ] || [ -e $conf.origine ] || cp -p $conf $conf.origine

echo "== Configuration"
cat > $conf <<EOF
{
"Dhcp4": {
    "interfaces-config": {
        "interfaces": [ "$carte" ],
        // Au démarrage de la VM, attendre que ZeroTier ait créé la carte.
        "service-sockets-max-retries": 60,
        "service-sockets-retry-wait-time": 2000
    },
    "lease-database": {
        "type": "memfile",
        "persist": true,
        "name": "/var/lib/kea/kea-leases4.csv"
    },
    "valid-lifetime": 3600,

    "option-data": [
        { "name": "domain-name-servers", "data": "192.168.17.10, 192.168.17.11" },
        { "name": "domain-name", "data": "groupe17.lab" },
        { "name": "domain-search", "data": "groupe17.lab" }
    ],

    // Pas d'option "routers" : le client garde Internet par sa propre box.
    "subnet4": [
        {
            "id": 17,
            "subnet": "192.168.17.0/24",
            "pools": [ { "pool": "192.168.17.101 - 192.168.17.150" } ],
            "reservations": [
                {
                    // client1 : l'adresse annoncée dans la zone DNS
                    "hw-address": "6a:6a:90:d7:52:99",
                    "ip-address": "192.168.17.100",
                    "hostname": "client1"
                }
            ]
        }
    ],

    "loggers": [
        {
            "name": "kea-dhcp4",
            "output_options": [ { "output": "stdout" } ],
            "severity": "INFO"
        }
    ]
}
}
EOF
chmod 644 $conf

# Vérifié avec le compte du service, pour ne pas laisser de fichiers appartenant à root.
runuser -u _kea -- kea-dhcp4 -t $conf >/dev/null
systemctl enable kea-dhcp4-server 2>/dev/null || true
systemctl restart kea-dhcp4-server
sleep 4

echo "== Vérification"
echo "kea : $(systemctl is-active kea-dhcp4-server)"
if ss -lunp | grep -q '192.168.17.5:67 '; then
    echo "OK : Kea écoute sur 192.168.17.5, port 67."
else
    echo "ECHEC : Kea n'écoute pas sur le port 67."
    journalctl -u kea-dhcp4-server -n 15 --no-pager
    exit 1
fi
echo "Pour voir les adresses données : sudo journalctl -u kea-dhcp4-server -f"
