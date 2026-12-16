#!/bin/bash
# TP DNS - groupe 17 - serveur ns1 (192.168.17.10), parties 1 à 3
# A lancer sur la VM ns1 : sudo bash ns1-bind9.sh
set -e

[ "$(id -u)" -eq 0 ] || { echo "Lance ce script avec sudo."; exit 1; }
[ "$(hostname)" = ns1 ] || { echo "Cette machine s'appelle $(hostname), pas ns1."; exit 1; }

echo "== Installation de BIND9"
apt-get update
apt-get install -y bind9 bind9-dnsutils

# Garde une copie des fichiers d'origine (au premier lancement seulement).
for f in named.conf.options named.conf.local; do
    [ -e /etc/bind/$f.origine ] || cp /etc/bind/$f /etc/bind/$f.origine
done
mkdir -p /etc/bind/zones

echo "== Partie 1 : cache récursif"
cat > /etc/bind/named.conf.options <<'EOF'
// Seules ces machines ont le droit d'interroger ns1.
acl lan {
    127.0.0.0/8;
    192.168.17.0/24;
};

options {
    directory "/var/cache/bind";

    listen-on { 127.0.0.1; 192.168.17.10; };
    listen-on-v6 { none; };

    // ns1 cherche lui-même les réponses pour le LAN et les garde en cache.
    recursion yes;
    allow-query { lan; };
    allow-recursion { lan; };

    // Redirecteurs : serveurs interrogés pour les noms d'Internet.
    forwarders { 8.8.8.8; 1.1.1.1; };
    forward only;

    dnssec-validation auto;

    // Personne ne peut copier la zone. Modifié en partie 5 pour ns2.
    allow-transfer { none; };
};
EOF

echo "== Parties 2 et 3 : déclaration des zones"
cat > /etc/bind/named.conf.local <<'EOF'
// Zone directe : nom -> IP
zone "groupe17.lab" {
    type master;
    file "/etc/bind/zones/db.groupe17.lab";
};

// Zone inverse : IP -> nom (réseau écrit à l'envers)
zone "17.168.192.in-addr.arpa" {
    type master;
    file "/etc/bind/zones/db.192.168.17";
};
EOF

cat > /etc/bind/zones/db.groupe17.lab <<'EOF'
$TTL 3600
@       IN  SOA ns1.groupe17.lab. admin.groupe17.lab. (
            2026121601  ; serial : à augmenter à chaque modification
            3600        ; refresh
            900         ; retry
            604800      ; expire
            300 )       ; cache des réponses négatives

; Serveurs DNS de la zone
@       IN  NS      ns1.groupe17.lab.
@       IN  NS      ns2.groupe17.lab.

; Machines
ns1     IN  A       192.168.17.10
ns2     IN  A       192.168.17.11
dhcp    IN  A       192.168.17.5
srv-web IN  A       192.168.17.20
; Adresse que Kea réservera à client1 en partie 4
client1 IN  A       192.168.17.100

; Alias
ssh     IN  CNAME   srv-web
novnc   IN  CNAME   srv-web

; Messagerie et texte libre
@       IN  MX  10  srv-web.groupe17.lab.
@       IN  TXT     "TP DNS - groupe 17"
EOF

cat > /etc/bind/zones/db.192.168.17 <<'EOF'
$TTL 3600
@   IN  SOA ns1.groupe17.lab. admin.groupe17.lab. (
        2026121601  ; serial : à augmenter à chaque modification
        3600        ; refresh
        900         ; retry
        604800      ; expire
        300 )       ; cache des réponses négatives

@   IN  NS  ns1.groupe17.lab.
@   IN  NS  ns2.groupe17.lab.

; Dernier nombre de l'IP -> nom complet, avec le point final
10  IN  PTR ns1.groupe17.lab.
11  IN  PTR ns2.groupe17.lab.
5   IN  PTR dhcp.groupe17.lab.
20  IN  PTR srv-web.groupe17.lab.
EOF
chmod 755 /etc/bind/zones
chmod 644 /etc/bind/named.conf.options /etc/bind/named.conf.local /etc/bind/zones/db.*

echo "== Validation (demandée par le TP)"
named-checkconf
named-checkzone groupe17.lab /etc/bind/zones/db.groupe17.lab
named-checkzone 17.168.192.in-addr.arpa /etc/bind/zones/db.192.168.17

echo "== Démarrage"
systemctl restart named
systemctl enable named 2>/dev/null || true
sleep 2
systemctl --no-pager --lines=0 status named

echo "== Tests depuis ns1"
echo "srv-web        -> $(dig @127.0.0.1 srv-web.groupe17.lab +short)"
echo "192.168.17.20  -> $(dig @127.0.0.1 -x 192.168.17.20 +short)"
echo "www.debian.org -> $(dig @127.0.0.1 www.debian.org +short | tail -1)"

if ! ip -4 addr | grep -q '192\.168\.17\.10/'; then
    echo "ATTENTION : l'adresse 192.168.17.10 n'est pas encore active."
    echo "Attends que ns1 soit autorisé sur ZeroTier, puis : sudo systemctl restart named"
fi
