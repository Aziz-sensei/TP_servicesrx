# Installation et configuration d'un serveur VNC avec TigerVNC

> **Cours :** Services Réseaux Avancés — L3 GLSI, DGI / ESP — Année académique 2026-2027
> **Enseignant :** Dr GUEYE
> **Binôme :** Abdoul Aziz Diop & Aïssata Mbaye

---

## Sommaire

1. [Introduction](#introduction)
2. [Partie 1 : Installation et configuration du serveur VNC](#partie-1--installation-et-configuration-du-serveur-vnc)
3. [Partie 2 : Connexion depuis une machine cliente](#partie-2--connexion-depuis-une-machine-cliente)
4. [Partie 3 : Sécurisation de la connexion VNC avec un tunnel SSH](#partie-3--sécurisation-de-la-connexion-vnc-avec-un-tunnel-ssh)
5. [Conclusion](#conclusion)

---

## Introduction

VNC (Virtual Network Computing) est un système de prise de contrôle à distance qui permet
d'afficher et d'utiliser le bureau graphique d'une machine depuis un autre poste du réseau.
Il repose sur le protocole RFB (Remote Framebuffer) et suit un modèle client-serveur : le
serveur partage son environnement graphique, tandis que le client affiche cet écran et lui
transmet les actions du clavier et de la souris.

Ce document présente la mise en place d'un serveur VNC (TigerVNC) sur une machine Debian
équipée de l'environnement de bureau XFCE, puis la connexion à ce serveur depuis un poste
client avec RealVNC Viewer. Il décrit enfin la sécurisation des échanges au moyen d'un tunnel
SSH, le protocole VNC ne chiffrant pas le trafic par défaut. Les difficultés rencontrées
pendant la configuration et les solutions retenues y sont également détaillées.

---

## Partie 1 : Installation et configuration du serveur VNC

### 1. Mise à jour de la machine

On s'est connecté à la machine serveur et on s'est assuré qu'elle est à jour avec la commande
suivante :

```bash
sudo apt update && sudo apt upgrade -y
```

![Mise à jour de la machine](captures/01-serveur-vnc/01-mise-a-jour-systeme.png)

### 2. Installation du serveur VNC

On a ensuite installé le serveur TigerVNC :

```bash
sudo apt install tigervnc-standalone-server -y
```

![Installation de TigerVNC](captures/01-serveur-vnc/02-installation-tigervnc.png)

### 3. Installation de l'environnement de bureau

Le serveur VNC a besoin d'un environnement graphique à partager. On installe donc XFCE, un
environnement léger et bien adapté aux sessions distantes :

```bash
sudo apt install xfce4 xfce4-goodies -y
```

![Installation de XFCE](captures/01-serveur-vnc/03-installation-xfce.png)

Pendant l'installation, une fenêtre de configuration demande de choisir le gestionnaire de
session graphique (lightdm). Il suffit de valider le choix proposé.

![Choix du gestionnaire de session](captures/01-serveur-vnc/04-choix-gestionnaire-session-lightdm.png)

### 4. Initialisation du serveur VNC

On lance une première session sur l'affichage `:2`. Lors du premier lancement, un mot de passe
est demandé ; il servira à authentifier les clients.

```bash
vncserver :2
```

![Initialisation du serveur VNC](captures/01-serveur-vnc/05-initialisation-vncserver.png)

La session s'arrête d'elle-même au bout de quelques secondes (message
« exited too early »). Il s'agit d'un problème de configuration du fichier de démarrage
`xstartup`, corrigé dans les étapes suivantes.

### 5. Arrêt du serveur pour la configuration avancée

Avant de modifier la configuration, on demande l'arrêt de la session :

```bash
vncserver -kill :2
```

![Arrêt du serveur](captures/01-serveur-vnc/06-arret-du-serveur.png)

Le message « No matching VNC server running for this user » indique que la session s'était
déjà arrêtée seule : il n'y avait donc plus rien à interrompre.

### 6. Personnalisation du fichier de configuration

Le fichier `~/.vnc/xstartup` définit ce qui est lancé à l'ouverture de la session. Dans un
premier temps, il contenait les lignes suivantes :

![Première version du fichier xstartup](captures/01-serveur-vnc/07-xstartup-version-initiale.png)

Il faut ensuite le rendre exécutable :

```bash
chmod +x ~/.vnc/xstartup
```

![Attribution du droit d'exécution](captures/01-serveur-vnc/08-droit-execution.png)

Avec cette configuration, la même erreur s'affichait toujours ; j'ai donc modifié le contenu
du fichier de la manière suivante :

![Version corrigée du fichier xstartup](captures/01-serveur-vnc/09-xstartup-version-corrigee.png)

Le fichier est ensuite rendu de nouveau exécutable :

![Droit d'exécution après correction](captures/01-serveur-vnc/10-droit-execution-apres-correction.png)

Les modifications apportées sont les suivantes :

- `exec dbus-launch --exit-with-session startxfce4` remplace `startxfce4 &` afin que le script
  reste actif tant que le bureau tourne ; avec `&`, le script se terminait aussitôt et la
  session était fermée.
- `unset SESSION_MANAGER` et `unset DBUS_SESSION_BUS_ADDRESS` évitent les conflits avec une
  session graphique déjà ouverte sur la machine.
- `[ -r $HOME/.Xresources ] && xrdb $HOME/.Xresources` ne charge le fichier `.Xresources` que
  s'il existe, ce qui supprime l'avertissement correspondant.

### 7. Relance du serveur VNC

J'ai relancé le serveur avec la commande `vncserver :2`, mais il n'écoutait qu'en local : il
était donc impossible de s'y connecter depuis RealVNC Viewer.

![Relance du serveur en écoute locale](captures/01-serveur-vnc/11-relance-ecoute-locale.png)

J'ai alors arrêté la session, puis je l'ai relancée en autorisant les connexions distantes
grâce à l'option `-localhost no`. La commande `ss -tlnp | grep 5902` confirme que le port 5902
est bien en écoute sur toutes les interfaces.

![Relance avec -localhost no et vérification du port](captures/01-serveur-vnc/12-relance-localhost-no-et-port-en-ecoute.png)

---

## Partie 2 : Connexion depuis une machine cliente

### 1. Installation du client VNC sur la machine cliente

Téléchargez un client VNC sur la machine cliente. Les clients les plus courants sont RealVNC
Viewer, TigerVNC Viewer ou Remmina pour Linux. RealVNC Viewer a été utilisé ici.

### 2. Connexion au serveur VNC

On a ouvert le client VNC et saisi l'adresse IP du serveur suivie du numéro d'affichage. Le
serveur a pour adresse 192.168.1.35 et la session utilise l'affichage `:2`, soit le port 5902 ;
l'adresse à saisir est donc **192.168.1.35:2**. Le client affiche d'abord l'écran de
connexion, puis un avertissement indiquant que la connexion n'est pas chiffrée, et enfin la
demande du mot de passe VNC défini précédemment.

![Écran de connexion](captures/02-client-vnc/01-ecran-de-connexion.png)

![Avertissement de connexion non chiffrée](captures/02-client-vnc/02-avertissement-connexion-non-chiffree.png)

![Saisie du mot de passe VNC](captures/02-client-vnc/03-saisie-mot-de-passe-vnc.png)

### 3. Test de la connexion

Une fois connecté, l'environnement de bureau du serveur apparaît sur l'écran du client.

![Bureau distant](captures/02-client-vnc/04-bureau-distant.png)

![Terminal ouvert dans la session distante](captures/02-client-vnc/05-terminal-distant.png)

Test de quelques interactions :

![Test des interactions](captures/02-client-vnc/06-test-interactions.png)

---

## Partie 3 : Sécurisation de la connexion VNC avec un tunnel SSH

Le protocole VNC ne chiffre pas les échanges, comme le rappelle l'avertissement affiché par le
client lors de la connexion. Il est donc recommandé de faire passer le trafic dans un tunnel
SSH, qui le chiffre de bout en bout.

### 1. Configuration du tunnel SSH

Sur la machine cliente, ouvrez un terminal et exécutez la commande suivante, en remplaçant
`user` et `serveur_ip` par le nom d'utilisateur et l'adresse IP du serveur. Elle redirige le
port local 5902 vers le port 5902 du serveur à travers la connexion SSH :

```bash
ssh -L 5902:localhost:5902 user@serveur_ip
```

![Ouverture du tunnel SSH](captures/03-tunnel-ssh/01-ouverture-du-tunnel.png)

### 2. Connexion au serveur VNC via le tunnel

Dans le client VNC, connectez-vous à **localhost:5902** au lieu de l'adresse IP du serveur.
L'avertissement de chiffrement s'affiche de nouveau : il concerne la liaison locale entre le
client VNC et l'entrée du tunnel, et ne remet pas en cause la protection assurée par SSH entre
les deux machines.

![Saisie de localhost:5902](captures/03-tunnel-ssh/02-saisie-localhost-5902.png)

![Avertissement affiché pour localhost](captures/03-tunnel-ssh/03-avertissement-sur-localhost.png)

![Bureau distant atteint par le tunnel](captures/03-tunnel-ssh/04-bureau-via-le-tunnel.png)

### 3. Vérification du tunnel SSH

Pour vérifier que la connexion passe bien par le tunnel, on consulte les journaux du service
SSH sur le serveur :

```bash
journalctl -u ssh -n 20 --no-pager
```

![Commande de consultation des journaux](captures/03-tunnel-ssh/05-commande-journalctl.png)

![Journaux du service SSH](captures/03-tunnel-ssh/06-journaux-ssh.png)

Les lignes « Accepted password » et « session opened » montrent que la connexion SSH de
l'utilisateur `aissata` a été acceptée et qu'une session a été ouverte depuis le poste client.

---

## Conclusion

Ce travail a permis de mettre en place un serveur VNC fonctionnel avec TigerVNC et XFCE sur
Debian, puis d'y accéder depuis un poste client avec RealVNC Viewer. Deux difficultés ont
marqué la configuration : l'arrêt prématuré de la session, résolu en corrigeant le fichier
`xstartup`, et l'écoute limitée à la machine locale, résolue grâce à l'option `-localhost no`.

Le tunnel SSH a ensuite permis de chiffrer la connexion, ce que VNC ne fait pas par lui-même.
Pour que ce tunnel soit réellement la seule voie d'accès, il serait préférable de relancer le
serveur en écoute locale uniquement (`-localhost yes`) et de bloquer le port 5902 au niveau du
pare-feu.

---

## Arborescence du dépôt

```
.
├── README.md
└── captures/
    ├── 01-serveur-vnc/
    ├── 02-client-vnc/
    └── 03-tunnel-ssh/
```
