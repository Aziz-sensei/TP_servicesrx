#!/bin/bash
# TP DNS - groupe 17 - partie 6 : sécurisation de ns1 et ns2
# Le même script sert aux deux serveurs. D'abord ns1, puis ns2 : sudo bash partie6.sh
set -e

[ "$(id -u)" -eq 0 ] || { echo "Lance ce script avec sudo."; exit 1; }
machine=$(hostname)
case "$machine" in
    ns1) ip=192.168.17.10 ;;
    ns2) ip=192.168.17.11 ;;
    *) echo "Cette machine s'appelle $machine : ce script est pour ns1 et ns2."; exit 1 ;;
esac
utilisateur=${SUDO_USER:-root}
maison=$(getent passwd "$utilisateur" | cut -d: -f6)
cle=/etc/bind/cle-tsig.conf
copie=$maison/cle-tsig.conf

command -v nft >/dev/null || { apt-get update; apt-get install -y nftables; apt-get clean; }

echo "== 1. Clé TSIG : ns2 devra prouver son identité"
if [ "$machine" = ns1 ]; then
    # La clé est créée ici, une seule fois. Elle ne doit jamais être publiée (ni capture, ni rapport).
    [ -s $cle ] || (umask 077; tsig-keygen -a hmac-sha256 cle-ns1-ns2 > $cle)
    install -m 600 -o "$utilisateur" -g "$(id -gn "$utilisateur")" $cle "$copie"
else
    if [ -s "$copie" ]; then
        install -m 640 "$copie" $cle
        rm -f "$copie"
    fi
    [ -s $cle ] || { echo "Clé absente : lance d'abord le script sur ns1, puis copie la clé ici."; exit 1; }
fi
chown root:bind $cle
chmod 640 $cle

if [ "$machine" = ns1 ]; then
cat > /etc/bind/named.conf.local <<'EOF'
include "/etc/bind/cle-tsig.conf";
include "/etc/bind/named.conf.journaux";

// Seul un serveur qui possède la clé peut copier les zones.
zone "groupe17.lab" {
    type master;
    file "/etc/bind/zones/db.groupe17.lab";
    allow-transfer { key cle-ns1-ns2; };
    notify explicit;
    also-notify { 192.168.17.11 key cle-ns1-ns2; };
};

zone "17.168.192.in-addr.arpa" {
    type master;
    file "/etc/bind/zones/db.192.168.17";
    allow-transfer { key cle-ns1-ns2; };
    notify explicit;
    also-notify { 192.168.17.11 key cle-ns1-ns2; };
};
EOF
else
cat > /etc/bind/named.conf.local <<'EOF'
include "/etc/bind/cle-tsig.conf";
include "/etc/bind/named.conf.journaux";

// ns2 signe ses demandes à ns1 avec la clé.
zone "groupe17.lab" {
    type slave;
    masters { 192.168.17.10 key cle-ns1-ns2; };
    file "/var/cache/bind/db.groupe17.lab";
};

zone "17.168.192.in-addr.arpa" {
    type slave;
    masters { 192.168.17.10 key cle-ns1-ns2; };
    file "/var/cache/bind/db.192.168.17";
};
EOF
fi

echo "== 2. Version de BIND masquée"
grep -q '^ *version ' /etc/bind/named.conf.options ||
    sed -i 's/^ *dnssec-validation auto;/&\n\n    \/\/ Ne pas révéler la version de BIND ni le nom du serveur.\n    version "non communiquee";\n    hostname none;\n    server-id none;/' /etc/bind/named.conf.options

echo "== 3. Journaux (taille limitée pour ne pas remplir le disque)"
install -d -m 750 -o bind -g bind /var/log/named
cat > /etc/bind/named.conf.journaux <<'EOF'
logging {
    channel securite {
        file "/var/log/named/securite.log" versions 2 size 2m;
        severity info;
        print-time yes;
        print-category yes;
    };
    channel requetes {
        file "/var/log/named/requetes.log" versions 2 size 5m;
        severity info;
        print-time yes;
    };
    category security { securite; };
    category xfer-in  { securite; };
    category xfer-out { securite; };
    category notify   { securite; };
    category queries  { requetes; };
};
EOF
chmod 644 /etc/bind/named.conf.local /etc/bind/named.conf.journaux

echo "== 4. Pare-feu : port 53 TCP et UDP réservé au LAN du TP"
# Seul le port 53 est filtré : SSH, ZeroTier et le reste ne changent pas.
cat > /etc/nftables-dns.conf <<'EOF'
table inet tp_dns
delete table inet tp_dns
table inet tp_dns {
    chain entree {
        type filter hook input priority 0; policy accept;
        iif lo accept
        ip saddr 192.168.17.0/24 udp dport 53 counter accept
        ip saddr 192.168.17.0/24 tcp dport 53 counter accept
        udp dport 53 counter drop
        tcp dport 53 counter drop
    }
}
EOF
cat > /etc/systemd/system/pare-feu-dns.service <<EOF
[Unit]
Description=Pare-feu DNS du TP
Before=named.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$(command -v nft) -f /etc/nftables-dns.conf

[Install]
WantedBy=multi-user.target
EOF
nft -f /etc/nftables-dns.conf
systemctl daemon-reload
systemctl enable pare-feu-dns 2>/dev/null

named-checkconf
systemctl restart named
sleep 4

echo "== Vérification sur $machine"
echo "named : $(systemctl is-active named)"
echo "version affichée : $(dig @$ip version.bind TXT CH +short)"
if [ "$machine" = ns1 ]; then
    echo "AXFR sans clé : $(dig @$ip groupe17.lab AXFR | grep -c 'Transfer failed') refus"
    echo "AXFR avec clé : $(dig @$ip groupe17.lab AXFR -k $cle | grep 'XFR size')"
else
    rndc retransfer groupe17.lab
    sleep 4
    echo "serial de ns1 : $(dig @192.168.17.10 groupe17.lab SOA +short | cut -d' ' -f3)"
    echo "serial de ns2 : $(dig @127.0.0.1 groupe17.lab SOA +short | cut -d' ' -f3)"
    grep 'Transfer completed\|TSIG' /var/log/named/securite.log | tail -3
fi
nft list table inet tp_dns
