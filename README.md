# Mise en place d'un service DNS avec BIND9

> **Cours :** Services Réseaux Avancés — L3 GLSI, DGI / ESP — Année académique 2026-2027
> **Enseignant :** Elhadji Ibra Diagne
> **Binôme (groupe 17) :** Abdoul Aziz Diop & Aïssata Mbaye

---

## Sommaire

1. [Introduction](#introduction)
2. [Préparation des machines](#préparation-des-machines)
3. [Partie 1 — Cache récursif](#partie-1--cache-récursif)
4. [Partie 2 — Zone directe](#partie-2--zone-directe)
5. [Partie 3 — Zone inverse](#partie-3--zone-inverse)
6. [Partie 4 — Intégration de Kea](#partie-4--intégration-de-kea)
7. [Partie 5 — Serveur secondaire](#partie-5--serveur-secondaire)
8. [Partie 6 — Sécurisation](#partie-6--sécurisation)
9. [Conclusion](#conclusion)

---

## Introduction

Ce TP met en place le service DNS complet du domaine `groupe17.lab` avec BIND9 : résolution et
cache, zones directe et inverse, distribution par Kea, serveur secondaire, puis sécurisation. Les
serveurs sont quatre VM Debian, et le client un PC Windows 11 situé sur un autre réseau.

**Plan d'adressage** (groupe 17, donc X = 17)

| Machine | Adresse | Rôle |
|---|---|---|
| `ns1` | `192.168.17.10` | DNS primaire (BIND 9.18) |
| `ns2` | `192.168.17.11` | DNS secondaire (BIND 9.18) |
| `dhcp` | `192.168.17.5` | Serveur DHCP Kea |
| `srv-web` | `192.168.17.20` | SSH et noVNC |
| `client1` | `192.168.17.100`, par DHCP | PC physique Windows 11 |

**Répartition du travail**

| Aïssata — côté serveurs | Aziz — côté client |
|---|---|
| Création et préparation des quatre VM | Création du réseau commun, attribution des adresses |
| BIND9 et zones sur `ns1` (parties 1 à 3), noVNC sur `srv-web` | Lancement à distance, par SSH, des parties 4 à 6 |
| Tests depuis `ns1`, et depuis une machine hors du LAN | Tests de chaque partie depuis `client1` |

Les configurations ont été appliquées par des scripts, fournis dans le dossier
[`scripts/`](scripts/). Les extraits cités plus bas en proviennent.

---

## Préparation des machines

### Clonage des VM

Les quatre serveurs sont des clones **intégraux** d'une même VM Debian 12. Le disque est copié lui
aussi : chaque clone est indépendant, et la VM d'origine reste intacte.

![Clonage de la VM pour ns2](captures/00-preparation/01-clonage-vm.png)

Un clone hérite du nom et des identifiants de l'original. Il faut donc lui donner une nouvelle
identité, ici pour `ns1` :

```bash
sudo hostnamectl set-hostname ns1
sudo sed -i 's/\baissata\b/ns1/g' /etc/hosts
sudo rm /etc/machine-id && sudo systemd-machine-id-setup
sudo rm /etc/ssh/ssh_host_* && sudo dpkg-reconfigure openssh-server
sudo reboot
```

| Élément changé | Pourquoi |
|---|---|
| Nom de la machine et `/etc/hosts` | Distinguer les serveurs entre eux |
| `machine-id` | Deux machines au même identifiant peuvent être confondues, notamment par un serveur DHCP |
| Clés SSH du serveur | Sinon toutes les VM présenteraient la même empreinte au client |

![Nouvelle identité de ns1](captures/00-preparation/02-ns1-nouvelle-identite.png)

Après le redémarrage, le nom est bien pris en compte :

![Nom de ns1 vérifié](captures/00-preparation/03-ns1-nom-verifie.png)

La mémoire de `ns1` a été portée à 2,9 Gio, ce qui laisse de la marge à BIND9 :

![Mémoire de ns1](captures/00-preparation/04-ns1-memoire.png)

La même procédure est appliquée aux autres VM, comme ici sur `dhcp`. La première suppression des
clés échoue à cause d'une faute de frappe (`§ssh_host_*`), et la commande est relancée :

![Nouvelle identité de dhcp](captures/00-preparation/05-dhcp-nouvelle-identite.png)

Sur `ns2`, on vérifie que l'adresse MAC (`08:00:27:77:76:79`) diffère de celle de `ns1`
(`08:00:27:6a:4e:47`), ce qui évite un conflit sur le réseau :

![Nom et adresse MAC de ns2](captures/00-preparation/06-ns2-nom-et-adresse-mac.png)

### Un réseau commun avec ZeroTier

Les VM et le client se trouvaient chez deux personnes différentes. Or le sujet demande un **même
réseau** `192.168.17.0/24`, et le DHCP de la partie 4 repose sur la diffusion (*broadcast*), qu'un
routeur ne laisse pas passer.

**ZeroTier** crée un réseau local virtuel par Internet. Il fonctionne au niveau Ethernet : les
machines se comportent comme si elles étaient branchées sur le même commutateur.

```bash
curl -s https://install.zerotier.com | sudo bash
sudo zerotier-cli join 08752e18b1c8836a
sudo zerotier-cli info
```

L'installation génère l'identifiant de la machine, ici `43c4a1935f` pour `ns1` :

![Identifiant ZeroTier de ns1](captures/00-preparation/07-ns1-identite-zerotier.png)

Chaque VM rejoint ensuite le réseau :

![ns1 rejoint le réseau](captures/00-preparation/08-ns1-rejoint-le-reseau.png)

![srv-web rejoint le réseau](captures/00-preparation/09-srv-web-rejoint-le-reseau.png)

![ns2 rejoint le réseau](captures/00-preparation/10-ns2-rejoint-le-reseau.png)

![dhcp rejoint le réseau](captures/00-preparation/11-dhcp-rejoint-le-reseau.png)

Le réseau est privé : une machine reste sans accès tant que son identifiant n'a pas été autorisé
dans l'interface d'administration. C'est aussi là que son adresse `192.168.17.x` lui est
attribuée. Elle apparaît alors sur une interface `ztcdcong63`, à côté de `enp0s3` qui reste
reliée à la box :

![Les deux réseaux de ns1](captures/00-preparation/12-ns1-deux-interfaces.png)

![Les deux réseaux de srv-web](captures/00-preparation/13-srv-web-deux-interfaces.png)

### Le poste client

Le PC Windows dispose de ZeroTier, de `dig` (par Ubuntu sous WSL) et d'un client SSH. L'essai vers
`8.8.8.8` vérifie seulement que `dig` fonctionne :

![Outils du client](captures/00-preparation/14-outils-du-client.png)

Il a d'abord reçu l'adresse provisoire `192.168.17.200`, en attendant que Kea lui en distribue une
à la partie 4 :

![Adresse provisoire du client](captures/00-preparation/15-client-adresse-provisoire.png)

Les quatre serveurs répondent au client :

![Ping des serveurs, début](captures/00-preparation/16-ping-des-serveurs-1.png)

![Ping des serveurs, fin](captures/00-preparation/17-ping-des-serveurs-2.png)

> **Remarque sur les captures :** les tests du client sont regroupés dans le script
> [`tests-client.ps1`](scripts/client/tests-client.ps1). Il affiche chaque commande lancée, sa
> sortie réelle, puis un verdict `[OK]` ou `[ECHEC]`.

---

## Partie 1 — Cache récursif

> *Installez BIND9 sur ns1 avec un redirecteur et une ACL limitée au LAN. Lancez deux fois le
> même dig et comparez le Query time.*

### 1.1 Configuration de ns1

```bash
sudo apt install bind9 bind9-dnsutils
```

Le fichier `/etc/bind/named.conf.options` réunit les trois éléments demandés :

```
acl lan {
    127.0.0.0/8;
    192.168.17.0/24;
};

options {
    listen-on { 127.0.0.1; 192.168.17.10; };

    recursion yes;
    allow-query { lan; };
    allow-recursion { lan; };

    forwarders { 8.8.8.8; 1.1.1.1; };
    forward only;
};
```

- **La récursion** : `ns1` cherche la réponse complète à la place du client, puis la garde en
  mémoire.
- **Le redirecteur** (`forwarders`) : pour les noms qu'il ne connaît pas, `ns1` interroge
  `8.8.8.8` ou `1.1.1.1`.
- **L'ACL** `lan` : seules les machines du réseau du TP sont servies. Un résolveur ouvert à tous
  pourrait être utilisé par des inconnus, notamment pour des attaques par amplification.

### 1.2 Comparaison des temps de réponse

**Depuis `ns1`**, la même requête passe de 11 ms à 0 ms :

```bash
dig @127.0.0.1 www.google.com | grep "Query time"
```

![Deux requêtes depuis ns1](captures/01-cache-recursif/01-ns1-deux-requetes.png)

**Depuis le client**, sur un nom que `ns1` n'a pas encore en mémoire, l'écart est bien plus net :

```bash
dig @192.168.17.10 www.kernel.org A
```

Première requête, **1884 ms** : `ns1` ne connaît pas la réponse et doit la demander au
redirecteur.

![Première requête](captures/01-cache-recursif/02-client-premiere-requete.png)

Seconde requête, **15 ms** :

![Seconde requête](captures/01-cache-recursif/03-client-seconde-requete.png)

| Test | 1<sup>re</sup> requête (redirecteur) | 2<sup>e</sup> requête (cache) |
|---|---|---|
| Depuis `ns1`, `www.google.com` | 11 ms | 0 ms |
| Depuis le client, `www.kernel.org` | 1884 ms | 15 ms |

Le 0 ms mesuré sur `ns1` montre que la recherche ne coûte plus rien une fois la réponse en cache.
Les 15 ms du client correspondent donc au seul trajet jusqu'à `ns1` : c'est le temps d'un ping
entre les deux machines. Le TTL du premier enregistrement est aussi passé de 60 à 59 secondes,
signe que la réponse vieillit dans le cache.

---

## Partie 2 — Zone directe

> *Créez les enregistrements SOA, NS, A (toutes les machines), CNAME (ssh, novnc → srv-web), MX
> et TXT. Validez avec named-checkzone, testez avec dig, puis connectez-vous par nom en SSH et
> noVNC.*

### 2.1 Écriture de la zone

La zone est déclarée dans `/etc/bind/named.conf.local`, et son contenu placé dans
`/etc/bind/zones/db.groupe17.lab` :

```
$TTL 3600
@       IN  SOA ns1.groupe17.lab. admin.groupe17.lab. (
            2026121601  ; serial : à augmenter à chaque modification
            3600        ; refresh
            900         ; retry
            604800      ; expire
            300 )       ; cache des réponses négatives

@       IN  NS      ns1.groupe17.lab.
@       IN  NS      ns2.groupe17.lab.

ns1     IN  A       192.168.17.10
ns2     IN  A       192.168.17.11
dhcp    IN  A       192.168.17.5
srv-web IN  A       192.168.17.20
client1 IN  A       192.168.17.100

ssh     IN  CNAME   srv-web
novnc   IN  CNAME   srv-web

@       IN  MX  10  srv-web.groupe17.lab.
@       IN  TXT     "TP DNS - groupe 17"
```

| Type | Rôle |
|---|---|
| SOA | Carte d'identité de la zone : serveur principal, contact, serial et durées |
| NS | Serveurs qui font autorité sur la zone |
| A | Nom vers adresse IPv4 |
| CNAME | Alias : `ssh` et `novnc` désignent `srv-web` |
| MX | Serveur de messagerie du domaine |
| TXT | Texte libre |

> **Point important :** le point final des noms complets est obligatoire. Sans lui, BIND ajoute
> le nom de la zone, et `ns1.groupe17.lab` deviendrait `ns1.groupe17.lab.groupe17.lab`.

Le script [`ns1-bind9.sh`](scripts/serveurs/ns1-bind9.sh) est déposé sur `ns1`. Il installe BIND9,
écrit les fichiers des parties 1 à 3, les valide, puis démarre le service :

![Script déposé sur ns1](captures/02-zone-directe/01-script-sur-ns1.png)

```bash
sudo bash ns1-bind9.sh
```

La validation demandée par le sujet repose sur ces commandes :

```bash
named-checkconf
named-checkzone groupe17.lab /etc/bind/zones/db.groupe17.lab
named-checkzone 17.168.192.in-addr.arpa /etc/bind/zones/db.192.168.17
```

![Validation des zones et démarrage de BIND9](captures/02-zone-directe/02-validation-et-demarrage.png)

Les **deux zones** sont chargées avec le serial `2026121601` et déclarées `OK`. Le service `named`
est `active (running)`, et ses trois premières réponses sont justes : un nom du domaine, une
adresse inverse et un nom d'Internet.

### 2.2 Tests avec dig

Les enregistrements sont d'abord interrogés depuis `ns1` :

![Tests dig depuis ns1](captures/02-zone-directe/03-ns1-tests-dig.png)

Les alias `ssh` et `novnc` renvoient bien vers `srv-web`, puis vers son adresse `192.168.17.20`.

Les mêmes tests sont refaits depuis le client, ce qui prouve que le service est accessible par le
réseau. L'indicateur `aa` (*authoritative answer*) montre que `ns1` répond avec sa propre zone, et
non depuis un cache.

![SOA et NS](captures/02-zone-directe/04-client-tests-dig-1.png)

![MX et TXT](captures/02-zone-directe/05-client-tests-dig-2.png)

![Enregistrements A et CNAME](captures/02-zone-directe/06-client-tests-dig-3.png)

![Fin des tests et bilan](captures/02-zone-directe/07-client-tests-dig-4.png)

### 2.3 Utiliser ce DNS sur les machines

`dig` interroge directement `ns1`. Pour que les autres programmes en profitent, chaque système doit
utiliser ce serveur.

**Sur le client Windows**, le navigateur et SSH en ont besoin. En attendant Kea, les DNS
`192.168.17.10` et `192.168.17.11` ont été saisis à la main sur la seule carte ZeroTier, avec
[`config-client.ps1`](scripts/client/config-client.ps1). La carte Wi-Fi n'a pas été modifiée.

Windows résout alors l'alias `ssh` vers `srv-web`, puis joint la machine par son nom :

![Résolution et ping depuis Windows](captures/02-zone-directe/08-resolution-depuis-windows.png)

**Sur `ns1`**, `/etc/resolv.conf` désignait encore la box (`192.168.1.1`). La commande `resolvectl`
étant absente, c'est NetworkManager qui gère ce fichier :

![ns1 utilise encore le DNS de la box](captures/02-zone-directe/09-ns1-dns-de-la-box.png)

Le réglage est donc fait avec `nmcli`, car une modification à la main du fichier serait écrasée :

```bash
sudo nmcli connection modify "Wired connection 1" ipv4.dns "192.168.17.10" \
  ipv4.dns-search "groupe17.lab" ipv4.ignore-auto-dns yes
sudo nmcli connection up "Wired connection 1"
cat /etc/resolv.conf
```

![ns1 utilise son propre DNS](captures/02-zone-directe/10-ns1-utilise-son-propre-dns.png)

`ns1` interroge désormais son propre serveur. En contrepartie, si `named` s'arrête, `ns1` ne résout
plus aucun nom.

### 2.4 Connexion par nom en SSH

```powershell
ssh aissata@ssh.groupe17.lab
```

![Connexion SSH par nom](captures/02-zone-directe/11-connexion-ssh-par-nom.png)

L'invite finale `aissata@srv-web` confirme que l'alias mène à la bonne machine.

### 2.5 Connexion par nom en noVNC, et incident

La page `http://novnc.groupe17.lab:6080/vnc.html` s'affichait, mais la connexion échouait :

![Échec de connexion noVNC](captures/02-zone-directe/12-novnc-echec.png)

La page étant servie, le DNS et la passerelle web fonctionnaient. Le problème se situait
derrière, au niveau du bureau virtuel. Le journal du service `bureau-vnc` montrait un
redémarrage en boucle :

![Redémarrages en boucle du bureau virtuel](captures/02-zone-directe/13-journal-bureau-vnc.png)

Deux causes se cumulaient :

1. **L'affichage `:1` était déjà pris** par le bureau de la VM, comme le montre le fichier `X1`
   dans `/tmp/.X11-unix`. Le bureau virtuel a été déplacé sur `:7`, donc sur le port `5907`.
2. **Le disque de `srv-web` était plein.** Le bureau échouait encore, avec ce message :

   ```
   Fatal server error:
   (EE) Could not write pid to lock file in /tmp/.tX7-lock
   ```

   Le serveur graphique ne pouvait plus écrire son fichier de verrou.

`ns1` était presque dans le même état, avec 54 Mo libres :

![Disque de ns1 presque plein](captures/02-zone-directe/14-disque-plein-ns1.png)

Les paquets téléchargés et gardés par `apt` ont été supprimés sur les deux VM. Il restait ensuite
758 Mo libres sur `srv-web` et 913 Mo sur `ns1` :

```bash
sudo apt-get clean
sudo systemctl restart bureau-vnc novnc
ss -ltn | grep -E '5907|6080'
```

> **Ce que l'incident nous a appris :** `systemctl is-active` affichait `active` alors que le
> bureau plantait, car la commande tombait entre deux redémarrages. Vérifier que le **port est en
> écoute** était bien plus fiable.

Le bureau de `srv-web` s'ouvre ensuite dans le navigateur, par son nom :

![Connexion noVNC par nom](captures/02-zone-directe/15-connexion-novnc-par-nom.png)

---

## Partie 3 — Zone inverse

> *Créez les PTR des machines fixes et testez avec dig -x.*

La zone inverse répond à la question contraire : quel nom porte cette adresse ? Le réseau s'écrit
à l'envers, dans le domaine réservé `in-addr.arpa`, soit `17.168.192.in-addr.arpa`. Le fichier
`/etc/bind/zones/db.192.168.17` contient un PTR par machine à adresse fixe :

```
10  IN  PTR ns1.groupe17.lab.
11  IN  PTR ns2.groupe17.lab.
5   IN  PTR dhcp.groupe17.lab.
20  IN  PTR srv-web.groupe17.lab.
```

`client1` n'y figure pas, puisque son adresse est attribuée par DHCP et que le sujet limite les
PTR aux machines fixes.

```bash
dig @192.168.17.10 -x 192.168.17.20 +short
```

![Tests de la zone inverse](captures/03-zone-inverse/01-tests-ptr.png)

Les quatre adresses renvoient le bon nom.

---

## Partie 4 — Intégration de Kea

> *Distribuez par DHCP les serveurs DNS et le domain-name. Vérifiez sur client1, puis testez ping
> srv-web (nom court).*

### 4.1 Configuration de Kea

Jusqu'ici, les DNS du client étaient saisis à la main. Kea les distribue désormais. Les éléments
essentiels de `/etc/kea/kea-dhcp4.conf` sont les suivants :

```json
"option-data": [
    { "name": "domain-name-servers", "data": "192.168.17.10, 192.168.17.11" },
    { "name": "domain-name", "data": "groupe17.lab" },
    { "name": "domain-search", "data": "groupe17.lab" }
],
"subnet4": [ {
    "subnet": "192.168.17.0/24",
    "pools": [ { "pool": "192.168.17.101 - 192.168.17.150" } ],
    "reservations": [ {
        "hw-address": "6a:6a:90:d7:52:99",
        "ip-address": "192.168.17.100",
        "hostname": "client1"
    } ]
} ]
```

Trois choix sont à relever :

- **Une réservation pour `client1`**, hors du pool. La zone DNS annonce `client1` en `.100` :
  l'adresse distribuée doit donc toujours être celle-là.
- **Une seule interface d'écoute**, celle du réseau du TP. Kea ne doit pas répondre aux appareils
  du réseau domestique.
- **Aucune passerelle annoncée.** Le client garde son accès Internet par sa propre box.

Le service démarre et écoute sur le port 67 :

![Kea en écoute](captures/04-integration-kea/01-kea-en-ecoute.png)

### 4.2 Vérification sur client1

L'adresse provisoire `.200` est retirée, les réglages manuels effacés, et la carte passée en
DHCP. Le client reçoit alors toute sa configuration de Kea :

![Bail reçu et ping par nom court](captures/04-integration-kea/02-bail-recu-et-ping-nom-court.png)

| Élément | Valeur reçue |
|---|---|
| Serveur DHCP | `192.168.17.5` |
| Adresse | `192.168.17.100` |
| Serveurs DNS | `192.168.17.10` et `192.168.17.11` |
| Domaine | `groupe17.lab` |
| Durée du bail | 1 heure |

La commande `ping srv-web` aboutit avec le nom court. La première ligne de la réponse en donne
l'explication : Windows a complété le nom en `srv-web.groupe17.lab` grâce au domaine reçu par
DHCP.

Ce résultat confirme aussi le choix de ZeroTier : l'échange DHCP, qui repose sur la diffusion, a
bien traversé Internet entre les deux domiciles.

---

## Partie 5 — Serveur secondaire

> *Configurez ns2 en secondaire avec allow-transfer et notify. Modifiez la zone en incrémentant
> le serial et vérifiez la propagation. Tentez un AXFR depuis le client. Arrêtez ns1 et vérifiez
> que la résolution fonctionne toujours.*

### 5.1 Configuration

Sur `ns1`, chaque zone autorise **uniquement `ns2`** à la copier, et prévient `ns2` de chaque
changement :

```
zone "groupe17.lab" {
    type master;
    file "/etc/bind/zones/db.groupe17.lab";
    allow-transfer { 192.168.17.11; };
    notify yes;
    also-notify { 192.168.17.11; };
};
```

Sur `ns2`, la zone n'est pas écrite à la main : elle est récupérée depuis `ns1`.

```
zone "groupe17.lab" {
    type slave;
    masters { 192.168.17.10; };
    file "/var/cache/bind/db.groupe17.lab";
};
```

La zone inverse est traitée de la même façon. `ns2` a aussi reçu les mêmes réglages de récursion
et de redirecteur que `ns1`, pour pouvoir le remplacer entièrement.

Les deux serveurs portent le même serial, `2026121601`. Le transfert complet (**AXFR**) tenté
depuis le client est refusé par les deux (`Transfer failed`) :

![Même serial et AXFR refusé](captures/05-serveur-secondaire/01-meme-serial-et-axfr-refuse.png)

Ce refus est le comportement voulu. Un AXFR accepté livrerait à n'importe qui la liste complète
des machines du réseau.

### 5.2 Modification de la zone et propagation

Avant la modification, le nom `nouveau.groupe17.lab` n'existe sur aucun des deux serveurs : la
réponse est `NXDOMAIN`.

![Avant la modification](captures/05-serveur-secondaire/02-avant-modification.png)

L'enregistrement `nouveau IN A 192.168.17.30` est ajouté **sur `ns1` seulement**, et le serial
passe de `2026121601` à `2026121602`. La zone est validée puis rechargée :

```bash
sudo named-checkzone groupe17.lab /etc/bind/zones/db.groupe17.lab
sudo rndc reload groupe17.lab
```

![Modification sur ns1](captures/05-serveur-secondaire/03-modification-sur-ns1.png)

Vu du client, les deux serveurs annoncent maintenant le nouveau serial et connaissent `nouveau` :

![Après la modification](captures/05-serveur-secondaire/04-apres-modification.png)

Personne n'est intervenu sur `ns2` : `ns1` l'a prévenu par `notify`, `ns2` a comparé les serials,
puis recopié la zone.

> **Point important :** le serial est le seul élément que `ns2` compare. Si on modifie la zone en
> oubliant de l'augmenter, `ns2` croit être à jour et continue de servir l'ancienne version.

### 5.3 Panne de ns1

Le service DNS de `ns1` est arrêté :

```bash
sudo systemctl stop named
```

![Résolution pendant la panne de ns1](captures/05-serveur-secondaire/05-panne-de-ns1.png)

`ns1` refuse la connexion, `ns2` répond à sa place, et Windows trouve toujours `srv-web` par son
nom sans aucun changement de configuration. C'est la raison pour laquelle le client connaît les
deux adresses. Le service a ensuite été relancé sur `ns1`.

---

## Partie 6 — Sécurisation

> *Protégez le transfert de zone par une clé TSIG, masquez la version de BIND, filtrez le port 53
> TCP/UDP et analysez les journaux.*

### 6.1 Clé TSIG sur le transfert de zone

En partie 5, `ns1` reconnaissait `ns2` à son **adresse IP**, qu'une autre machine pourrait
usurper. Avec TSIG, les deux serveurs partagent une clé secrète qui signe leurs échanges.

La clé est créée sur `ns1`, copiée sur `ns2` par `scp`, et lisible seulement par `root` et par
BIND :

```bash
tsig-keygen -a hmac-sha256 cle-ns1-ns2
```

```
// ns1
allow-transfer { key cle-ns1-ns2; };
also-notify { 192.168.17.11 key cle-ns1-ns2; };

// ns2
masters { 192.168.17.10 key cle-ns1-ns2; };
```

Après l'application, `ns2` retransfère la zone, et son journal montre la signature :

```
xfer-in: transfer of 'groupe17.lab/IN' from 192.168.17.10#53: connected using 192.168.17.10#53 TSIG cle-ns1-ns2
xfer-in: zone groupe17.lab/IN: transferred serial 2026121602: TSIG 'cle-ns1-ns2'
xfer-in: transfer of 'groupe17.lab/IN' from 192.168.17.10#53: Transfer completed: 1 messages, 14 records
```

> La valeur de la clé est un secret : elle ne figure ni dans ce rapport, ni dans les scripts du
> dépôt.

### 6.2 Version de BIND masquée

Avant, n'importe quel client pouvait lire la version exacte du serveur, et donc chercher les
failles connues qui lui correspondent :

```bash
dig @192.168.17.10 version.bind TXT CH +short
```

![Version visible avant sécurisation](captures/06-securisation/01-version-visible-avant.png)

Trois options sont ajoutées dans `named.conf.options` sur les deux serveurs :

```
version "non communiquee";
hostname none;
server-id none;
```

Les tests relancés depuis le client montrent, sur `ns1` puis `ns2` : l'AXFR sans clé refusé, la
version remplacée par `non communiquee`, et un service qui répond toujours au LAN en UDP comme
en TCP.

![Tests de sécurité, ns1](captures/06-securisation/02-tests-securite-1.png)

![Tests de sécurité, suite](captures/06-securisation/03-tests-securite-2.png)

![Tests de sécurité, bilan](captures/06-securisation/04-tests-securite-3.png)

Masquer la version ne corrige aucune faille. Cela complique seulement le repérage, et ne
dispense pas des mises à jour.

### 6.3 Filtrage du port 53

Le port 53 est réservé au réseau du TP avec `nftables`, en UDP **et** en TCP. UDP porte la
plupart des requêtes, et TCP les transferts de zone et les réponses volumineuses.

```
chain entree {
    type filter hook input priority 0; policy accept;
    iif lo accept
    ip saddr 192.168.17.0/24 udp dport 53 counter accept
    ip saddr 192.168.17.0/24 tcp dport 53 counter accept
    udp dport 53 counter drop
    tcp dport 53 counter drop
}
```

Seul le port 53 est filtré, pour ne pas couper SSH ni ZeroTier.

Pour vérifier le blocage, il fallait une machine **hors** du LAN du TP. Le PC qui héberge les VM
convient : il atteint `ns1` par son adresse domestique `192.168.1.78`, et non par
`192.168.17.0/24`.

```bat
nslookup srv-web.groupe17.lab 192.168.1.78
```

![Machine hors du LAN bloquée](captures/06-securisation/06-machine-hors-lan-bloquee.jpg)

Les cinq tentatives expirent. Juste après, les compteurs du pare-feu sont relus sur `ns1` :

```bash
sudo nft list table inet tp_dns
```

```
ip saddr 192.168.17.0/24 udp dport 53 counter packets 93 bytes 6338 accept
ip saddr 192.168.17.0/24 tcp dport 53 counter packets 18 bytes 1241 accept
udp dport 53 counter packets 5 bytes 345 drop
tcp dport 53 counter packets 0 bytes 0 drop
```

Cinq tentatives, **cinq paquets rejetés** : c'est bien le pare-feu qui a bloqué cette machine,
pendant que les requêtes du LAN passaient.

### 6.4 Analyse des journaux

BIND écrit dans deux fichiers de taille limitée, pour ne pas remplir les disques à nouveau :
`securite.log` pour les refus et les transferts, `requetes.log` pour les questions posées.

```bash
sudo grep -E 'denied|TSIG' /var/log/named/securite.log | tail -4
sudo grep 'groupe17.lab IN' /var/log/named/requetes.log | tail -4
```

![Journaux de ns1](captures/06-securisation/05-journaux-ns1.png)

| Heure | Source | Événement | Interprétation |
|---|---|---|---|
| 17:41:54 | `ns1` (`.10`) | `AXFR/IN' denied` | Essai local sans clé, fait par le script |
| 17:41:54 | `ns1` (`.10`) | `AXFR started: TSIG` | Le même essai avec la clé, accepté |
| 17:44:12 | `ns2` (`.11`) | `AXFR started: TSIG` | Copie légitime par le secondaire |
| 17:49:16 | `client1` (`.100`) | `AXFR/IN' denied` | Notre tentative depuis le client, refusée |
| 17:49:17 et 17:49:18 | `client1` (`.100`) | `query … IN SOA` | Les tests du port 53 en UDP, puis en TCP (`T`) |
| 17:50 | `client1` (`.100`) | `query: wpad.groupe17.lab` | Requête automatique de Windows, qui cherche un proxy |

Les journaux permettent donc de savoir qui a tenté quoi, et quand. La dernière ligne montre qu'ils
révèlent aussi des requêtes que l'utilisateur n'a pas faites lui-même.

---

## Conclusion

Les six parties du sujet ont été traitées et vérifiées, depuis les serveurs comme depuis le client.
`ns1` répond plus vite grâce à son cache et fait autorité sur `groupe17.lab`, Kea configure
`client1` automatiquement, et `ns2` prend le relais quand `ns1` s'arrête. Les transferts sont
signés, et le port 53 est fermé aux machines extérieures.

L'incident de noVNC nous a surtout appris à remonter une panne maillon par maillon : le message du
navigateur évoquait la connexion, alors que le disque était plein. Une limite demeure : les quatre
VM tournent sur le même PC, donc `ns2` protège d'une panne de `ns1`, mais pas d'une panne de ce PC.

---

## Arborescence du dépôt

```
.
├── README.md
├── captures/
│   ├── 00-preparation/
│   ├── 01-cache-recursif/
│   ├── 02-zone-directe/
│   ├── 03-zone-inverse/
│   ├── 04-integration-kea/
│   ├── 05-serveur-secondaire/
│   └── 06-securisation/
└── scripts/
    ├── serveurs/
    │   ├── ns1-bind9.sh          parties 1 à 3, sur ns1
    │   ├── srv-web-novnc.sh      partie 2, sur srv-web
    │   ├── dhcp-kea.sh           partie 4, sur dhcp
    │   ├── ns1-partie5.sh        partie 5, sur ns1
    │   ├── ns2-partie5.sh        partie 5, sur ns2
    │   ├── ns1-propagation.sh    partie 5, sur ns1
    │   └── partie6.sh            partie 6, sur ns1 puis ns2
    └── client/
        ├── config-client.ps1     DNS manuel ou DHCP sur la carte ZeroTier
        └── tests-client.ps1      tests de chaque partie
```
