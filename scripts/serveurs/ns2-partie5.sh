#!/bin/bash
# TP DNS - groupe 17 - ns2 (192.168.17.11), partie 5 : serveur DNS secondaire
# A lancer sur ns2, APRES le script de ns1 : sudo bash ns2-partie5.sh
set -e

[ "$(id -u)" -eq 0 ] || { echo "Lance ce script avec sudo."; exit 1; }
[ "$(hostname)" = ns2 ] || { echo "Cette machine s'appelle $(hostname), pas ns2."; exit 1; }

echo "== Place disponible"
apt-get clean
libre=$(df --output=avail -m / | tail -1 | tr -d ' ')
echo "$libre Mo libres"
[ "$libre" -ge 300 ] || { echo "Pas assez de place : il faut au moins 300 Mo."; exit 1; }

echo "== Installation de BIND9"
apt-get update
apt-get install -y bind9 bind9-dnsutils
apt-get clean

for f in named.conf.options named.conf.local; do
    [ -e /etc/bind/$f.origine ] || cp /etc/bind/$f /etc/bind/$f.origine
done

echo "== Configuration"
cat > /etc/bind/named.conf.options <<'EOF'
// Seules ces machines ont le droit d'interroger ns2.
acl lan {
    127.0.0.0/8;
    192.168.17.0/24;
};

options {
    directory "/var/cache/bind";

    listen-on { 127.0.0.1; 192.168.17.11; };
    listen-on-v6 { none; };

    // ns2 rend les mêmes services que ns1, pour le remplacer en cas de panne.
    recursion yes;
    allow-query { lan; };
    allow-recursion { lan; };
    forwarders { 8.8.8.8; 1.1.1.1; };
    forward only;
    dnssec-validation auto;

    // Personne ne copie la zone depuis ns2.
    allow-transfer { none; };
};
EOF

cat > /etc/bind/named.conf.local <<'EOF'
// ns2 ne contient pas de zone écrite à la main : il la copie depuis ns1.
zone "groupe17.lab" {
    type slave;
    masters { 192.168.17.10; };
    file "/var/cache/bind/db.groupe17.lab";
};

zone "17.168.192.in-addr.arpa" {
    type slave;
    masters { 192.168.17.10; };
    file "/var/cache/bind/db.192.168.17";
};
EOF
chmod 644 /etc/bind/named.conf.options /etc/bind/named.conf.local

named-checkconf
systemctl restart named
systemctl enable named 2>/dev/null || true
sleep 5

echo "== Vérification"
echo "named : $(systemctl is-active named)"
s1=$(dig @192.168.17.10 groupe17.lab SOA +short | cut -d' ' -f3)
s2=$(dig @127.0.0.1 groupe17.lab SOA +short | cut -d' ' -f3)
echo "serial de ns1 : $s1"
echo "serial de ns2 : $s2"
if [ -n "$s2" ] && [ "$s1" = "$s2" ]; then
    echo "OK : ns2 a bien copié la zone."
else
    echo "ECHEC : ns2 n'a pas copié la zone. Le script de ns1 a-t-il été lancé avant ?"
    exit 1
fi
