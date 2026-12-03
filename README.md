# Accès à un bureau distant avec noVNC

> **Cours :** Services Réseaux Avancés — L3 GLSI, DGI / ESP — Année académique 2026-2027
> **Enseignant :** Dr GUEYE
> **Binôme :** Abdoul Aziz Diop & Aïssata Mbaye

---

## Sommaire

1. [Introduction](#introduction)
2. [Étape 1 : Installation des composants](#étape-1--installation-des-composants)
3. [Étape 2 : Configuration du serveur VNC](#étape-2--configuration-du-serveur-vnc)
4. [Étape 3 : Lancement de noVNC et accès via le navigateur](#étape-3--lancement-de-novnc-et-accès-via-le-navigateur)
5. [Étape 4 : Sécurisation de la connexion avec un tunnel SSH](#étape-4--sécurisation-de-la-connexion-avec-un-tunnel-ssh-optionnel)
6. [Étape 5 : Connexion, stabilité du service et questions de réflexion](#étape-5--connexion-stabilité-du-service-et-questions-de-réflexion)
7. [Conclusion](#conclusion)

---

## Introduction

noVNC est un client VNC écrit en HTML5 et en JavaScript : il s'exécute directement dans le
navigateur web et ne demande aucune installation sur le poste client. Comme un navigateur ne
peut pas ouvrir de connexion TCP classique, noVNC s'appuie sur Websockify, un intermédiaire
qui traduit les connexions WebSocket du navigateur en connexions TCP vers le serveur VNC.

Ce document décrit l'installation d'un serveur VNC (TigerVNC), de noVNC et de Websockify sur
une machine Linux, puis l'accès au bureau distant depuis un navigateur. Il présente ensuite la
sécurisation de la connexion par un tunnel SSH, la stabilité du service après un redémarrage,
et se termine par des questions de réflexion sur l'architecture de noVNC.

---

## Étape 1 : Installation des composants

### 1. Mise à jour du système

```bash
sudo apt update && sudo apt upgrade -y
```

![Mise à jour du système](captures/01-installation/01-mise-a-jour-systeme.png)

### 2. Installation du serveur VNC

Installons TigerVNC sur la machine Linux :

```bash
sudo apt install tigervnc-standalone-server -y
```

![Installation de TigerVNC](captures/01-installation/02-installation-tigervnc.png)

### 3. Installation de noVNC

Clonage du dépôt noVNC depuis GitHub dans un répertoire de votre choix, par exemple `/opt/`.
Il faut d'abord installer git :

```bash
sudo apt install git -y
```

![Installation de git](captures/01-installation/03-installation-git.png)

```bash
cd /opt
sudo git clone https://github.com/novnc/noVNC.git
```

![Clonage du dépôt noVNC](captures/01-installation/04-clonage-depot-novnc.png)

Ensuite on s'est placé dans le répertoire noVNC :

```bash
cd /opt/noVNC
```

![Répertoire noVNC](captures/01-installation/05-repertoire-novnc.png)

### 4. Installation de Websockify

Websockify est requis pour servir noVNC. Il peut s'installer via pip (Python), dont
l'installation est la première étape :

```bash
sudo apt install python3-pip -y
```

![Installation de python3-pip](captures/01-installation/06-installation-python3-pip.png)

J'ai d'abord essayé de l'installer avec la commande `sudo pip3 install websockify`, mais cela
ne fonctionnait pas ; j'ai donc utilisé le paquet Debian :

```bash
sudo apt install websockify -y
```

![Installation de websockify par apt](captures/01-installation/07-installation-websockify-apt.png)

La commande suivante confirme que Websockify est bien installé :

```bash
which websockify
```

![Vérification de l'installation de websockify](captures/01-installation/08-verification-websockify.png)

---

## Étape 2 : Configuration du serveur VNC

### 1. Lancement d'une session VNC

Initialisez une session VNC sur le serveur pour que l'utilisateur puisse y accéder. La
session `:2` utilise le port 5902.

```bash
vncserver :2
```

![Lancement de la session VNC](captures/02-serveur-vnc/01-lancement-session-vnc.png)

### 2. Configuration du fichier xstartup

Comme avec VNC, la configuration qu'on nous a donnée ne marche pas, donc on l'a changée :

![Fichier xstartup corrigé](captures/02-serveur-vnc/02-xstartup-corrige.png)

![Attribution du droit d'exécution](captures/02-serveur-vnc/03-droit-execution.png)

### 3. Redémarrage de la session VNC

Redémarrage du serveur VNC pour appliquer les modifications :

```bash
vncserver -kill :2
vncserver :2
```

![Redémarrage de la session VNC](captures/02-serveur-vnc/04-redemarrage-session.png)

---

## Étape 3 : Lancement de noVNC et accès via le navigateur

### 1. Lancement de Websockify pour le tunneling

Websockify est nécessaire pour établir la connexion entre le serveur VNC et le navigateur.
Nous l'avons lancé avec les commandes suivantes :

```bash
cd /opt/noVNC
./utils/novnc_proxy --vnc localhost:5902
```

Ici, `localhost:5902` désigne le port du serveur VNC (session `:2`). Le proxy écoute sur le
port 6080 et sert les fichiers de noVNC.

![Lancement du proxy noVNC](captures/03-novnc-navigateur/01-lancement-novnc-proxy.png)

La sortie du proxy confirme la configuration : écoute sur le port 6080, racine web
`/opt/noVNC`, redirection de `:6080` vers `localhost:5902`, et surtout la mention
**No SSL/TLS support (no cert file)** — c'est elle qui motive l'étape 4.

### 2. Accès à noVNC via le navigateur

Une fois noVNC lancé, nous y avons accédé en ouvrant un navigateur web et en entrant
l'adresse suivante :

```
http://192.168.1.35:6080/vnc.html
```

![Page noVNC dans le navigateur](captures/03-novnc-navigateur/02-acces-navigateur.png)

La page de noVNC s'affiche avec son bouton de connexion. Le navigateur signale la page comme
« Non sécurisée » et noVNC affiche son propre bandeau d'avertissement, puisque la liaison est
en HTTP et non en HTTPS.

---

## Étape 4 : Sécurisation de la connexion avec un tunnel SSH (optionnel)

Le proxy lancé ci-dessus n'utilise ni SSL ni TLS : sans protection supplémentaire, les données
circulent en clair. Pour sécuriser la connexion, nous avons créé un tunnel SSH entre le client
et le serveur.

### 1. Création du tunnel

Sur la machine cliente, on a exécuté la commande suivante :

```bash
ssh -L 6080:localhost:6080 aissata@192.168.1.35
```

![Création du tunnel SSH](captures/04-tunnel-ssh/01-creation-du-tunnel.png)

### 2. Accès à noVNC par le tunnel

On a accédé à noVNC avec un navigateur, en utilisant l'adresse suivante :

```
http://localhost:6080/vnc.html
```

![Accès à noVNC par le tunnel](captures/04-tunnel-ssh/02-acces-via-localhost.png)

---

## Étape 5 : Connexion, stabilité du service et questions de réflexion

### 1. Connexion VNC

Après avoir cliqué sur le bouton de connexion, noVNC demande le mot de passe VNC, puis le
bureau du serveur s'affiche dans le navigateur.

![Demande du mot de passe VNC](captures/05-connexion-stabilite/01-demande-mot-de-passe.png)

![Bureau du serveur affiché dans le navigateur](captures/05-connexion-stabilite/02-bureau-dans-le-navigateur.png)

### 2. Stabilité du service

Après un redémarrage de la machine, ni VNC ni noVNC ne sont actifs : aucun port n'écoute
(5902, 6080) et la session `:2` apparaît comme *stale* (processus disparu). Les services ayant
été lancés manuellement, ils ne sont pas enregistrés auprès de systemd et rien ne redémarre
automatiquement. Il faut donc relancer le serveur VNC et noVNC à la main, ou créer des unités
systemd pour les démarrer au boot.

![État des services après redémarrage](captures/05-connexion-stabilite/03-etat-apres-redemarrage.png)

### 3. Questions de réflexion

#### Utilité de Websockify dans l'architecture de noVNC

Le problème est qu'un navigateur ne sait pas ouvrir une connexion TCP classique : il ne
connaît que HTTP et WebSocket. Or un serveur VNC parle le protocole RFB sur du TCP. Websockify
sert d'intermédiaire entre les deux : il reçoit les connexions WebSocket du navigateur sur le
port 6080, les retransmet en TCP vers le serveur VNC (port 5902), puis fait le chemin inverse
pour renvoyer les réponses. Dans ce TP, le script `novnc_proxy` s'appuie aussi sur lui pour
fournir les fichiers de noVNC (`vnc.html` et le JavaScript). Sans Websockify, le navigateur
n'aurait aucun moyen de joindre le serveur VNC.

#### Différence entre noVNC et les autres clients VNC standards

La principale différence est que noVNC tourne directement dans le navigateur, puisqu'il est
écrit en HTML5 et en JavaScript : il n'y a rien à installer. Les clients classiques (RealVNC
Viewer, TigerVNC Viewer, Remmina) sont des applications à installer sur chaque poste. Ils
communiquent directement en RFB sur TCP, alors que noVNC passe par WebSocket et a donc besoin
de Websockify côté serveur. De plus, noVNC fonctionne sur tout appareil équipé d'un navigateur
(PC, tablette, téléphone) et utilise le port 6080, alors que les clients natifs se connectent
sur les ports 5900 et suivants.

#### Avantages et inconvénients de noVNC par rapport à une application VNC native

**Avantages :**

- Il n'y a rien à installer ni à mettre à jour sur le poste client.
- Il fonctionne depuis n'importe quel système ou appareil doté d'un navigateur.
- Son trafic ressemble à du trafic web, donc il passe plus facilement les pare-feu.
- Il peut s'intégrer dans un portail web.

**Inconvénients :**

- Il est en général moins fluide et moins performant qu'un client natif.
- Ses fonctionnalités sont plus limitées (transfert de fichiers, multi-écrans, presse-papiers).
- Il ajoute un composant à installer et à sécuriser (Websockify, avec le port 6080 exposé).
- Sans HTTPS, les données circulent en clair : il faut donc passer par un tunnel SSH ou mettre
  en place un certificat TLS.

---

## Conclusion

Ce travail a permis de déployer un accès à un bureau Linux directement depuis un navigateur
web, grâce à la combinaison de TigerVNC, de Websockify et de noVNC. Le serveur VNC fournit le
bureau, Websockify assure la traduction entre WebSocket et TCP, et noVNC affiche le bureau
dans la page web, sans logiciel à installer sur le client.

Deux limites ont toutefois été relevées. D'une part, le proxy n'utilise pas de chiffrement :
le tunnel SSH (ou un certificat TLS) est indispensable pour protéger les échanges. D'autre
part, les services lancés manuellement ne redémarrent pas après un redémarrage de la machine,
ce que des unités systemd permettraient de corriger.

---

## Arborescence du dépôt

```
.
├── README.md
└── captures/
    ├── 01-installation/
    ├── 02-serveur-vnc/
    ├── 03-novnc-navigateur/
    ├── 04-tunnel-ssh/
    └── 05-connexion-stabilite/
```
