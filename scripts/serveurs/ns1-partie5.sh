#!/bin/bash
# TP DNS - groupe 17 - ns1, partie 5 : autorise ns2 à copier les zones et le prévient des changements
# A lancer sur ns1, AVANT le script de ns2 : sudo bash ns1-partie5.sh
set -e

[ "$(id -u)" -eq 0 ] || { echo "Lance ce script avec sudo."; exit 1; }
[ "$(hostname)" = ns1 ] || { echo "Cette machine s'appelle $(hostname), pas ns1."; exit 1; }

cat > /etc/bind/named.conf.local <<'EOF'
// Zone directe : nom -> IP
zone "groupe17.lab" {
    type master;
    file "/etc/bind/zones/db.groupe17.lab";
    allow-transfer { 192.168.17.11; };  // seul ns2 peut copier la zone
    notify yes;                         // prévient ns2 à chaque changement
    also-notify { 192.168.17.11; };
};

// Zone inverse : IP -> nom (réseau écrit à l'envers)
zone "17.168.192.in-addr.arpa" {
    type master;
    file "/etc/bind/zones/db.192.168.17";
    allow-transfer { 192.168.17.11; };
    notify yes;
    also-notify { 192.168.17.11; };
};
EOF

named-checkconf
systemctl restart named
sleep 2
echo "named : $(systemctl is-active named)"
echo "serial de ns1 : $(dig @127.0.0.1 groupe17.lab SOA +short | cut -d' ' -f3)"
