#!/bin/bash
# TP DNS - groupe 17 - noVNC sur srv-web (192.168.17.20), partie 2
# noVNC affiche un bureau de srv-web dans un navigateur.
# A lancer sur la VM srv-web : sudo bash srv-web-novnc.sh
set -e

[ "$(id -u)" -eq 0 ] || { echo "Lance ce script avec sudo."; exit 1; }
[ "$(hostname)" = srv-web ] || { echo "Cette machine s'appelle $(hostname), pas srv-web."; exit 1; }
utilisateur=${SUDO_USER:-}
if [ -z "$utilisateur" ] || [ "$utilisateur" = root ]; then
    echo "Lance ce script avec sudo depuis ton compte normal, pas en root."; exit 1
fi
maison=$(getent passwd "$utilisateur" | cut -d: -f6)

echo "== Installation"
apt-get update
apt-get install -y openssh-server tigervnc-standalone-server tigervnc-tools novnc websockify openbox xterm

echo "== Mot de passe VNC"
install -d -m 700 -o "$utilisateur" -g "$(id -gn "$utilisateur")" "$maison/.vnc"
if [ -s "$maison/.vnc/passwd" ]; then
    echo "Un mot de passe VNC existe déjà, il est conservé. Pour le changer : vncpasswd"
else
    echo "Choisis un mot de passe de 6 à 8 caractères, différent de celui de ton compte."
    echo "A la question 'view-only password', réponds n."
    runuser -u "$utilisateur" -- vncpasswd "$maison/.vnc/passwd"
fi

echo "== Bureau virtuel et passerelle web"
cat > /usr/local/bin/bureau-vnc <<'EOF'
#!/bin/sh
# Ecran virtuel :7 (port 5907), car :0 et :1 servent au bureau de la VM, accessible seulement depuis srv-web.
Xtigervnc :7 -localhost -SecurityTypes VncAuth -PasswordFile "$HOME/.vnc/passwd" \
    -geometry 1280x720 -depth 24 -desktop srv-web &
serveur=$!
sleep 2
export DISPLAY=:7
openbox &
xterm -geometry 100x30+60+60 -T "srv-web" &
wait $serveur
EOF
chmod 755 /usr/local/bin/bureau-vnc

cat > /etc/systemd/system/bureau-vnc.service <<EOF
[Unit]
Description=Bureau virtuel VNC du TP
After=network.target

[Service]
User=$utilisateur
Environment=HOME=$maison
WorkingDirectory=$maison
ExecStart=/usr/local/bin/bureau-vnc
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

# Ecoute seulement sur l'adresse du TP. Si ZeroTier n'est pas encore prêt, réessaie.
cat > /etc/systemd/system/novnc.service <<EOF
[Unit]
Description=noVNC du TP (navigateur vers bureau VNC)
After=bureau-vnc.service

[Service]
User=$utilisateur
ExecStart=/usr/bin/websockify --web /usr/share/novnc 192.168.17.20:6080 localhost:5907
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable bureau-vnc novnc
systemctl restart bureau-vnc novnc
sleep 4

echo "== Vérification"
for service in ssh bureau-vnc novnc; do
    echo "$service : $(systemctl is-active $service || true)"
done
ss -ltn | grep -E ':(22|5907|6080) ' || true
echo "Adresse à ouvrir depuis le client : http://novnc.groupe17.lab:6080/vnc.html"
