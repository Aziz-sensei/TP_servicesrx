# Mise en place d'un service DNS avec BIND9

> **Cours :** Services Réseaux Avancés — L3 GLSI, DGI / ESP — Année académique 2026-2027
> **Enseignant :** Elhadji Ibra Diagne
> **Binôme (groupe 17) :** Abdoul Aziz Diop & Aïssata Mbaye

---

## Sommaire

1. [Introduction](#introduction)
2. [Mise en réseau des machines](#mise-en-réseau-des-machines)
3. [Partie 1 — Cache récursif](#partie-1--cache-récursif)
4. [Partie 2 — Zone directe](#partie-2--zone-directe)
5. [Partie 3 — Zone inverse](#partie-3--zone-inverse)
6. [Partie 4 — Intégration de Kea](#partie-4--intégration-de-kea)
7. [Partie 5 — Serveur secondaire](#partie-5--serveur-secondaire)
8. [Partie 6 — Sécurisation](#partie-6--sécurisation)
9. [Conclusion](#conclusion)

---

## Introduction

Ce TP consiste à construire le service DNS complet d'un petit réseau : un serveur BIND9 qui
résout les noms d'Internet et ceux du domaine `groupe17.lab`, un second serveur capable de
prendre le relais, un serveur Kea qui distribue automatiquement la configuration aux clients,
puis la sécurisation de l'ensemble.

Le rapport suit les six parties du sujet. Pour chacune, il présente la configuration appliquée
sur les serveurs, puis les vérifications faites depuis le poste client.

**Plan d'adressage retenu** (groupe 17, donc X = 17)

| Machine | Adresse | Rôle | Système |
|---|---|---|---|
| `ns1` | `192.168.17.10` | DNS primaire (BIND 9.18) | VM Debian 12 |
| `ns2` | `192.168.17.11` | DNS secondaire (BIND 9.18) | VM Debian 12 |
| `dhcp` | `192.168.17.5` | Serveur DHCP Kea | VM Debian 12 |
| `srv-web` | `192.168.17.20` | SSH et noVNC | VM Debian 12 |
| `client1` | `192.168.17.100`, par DHCP | Poste de test | PC physique Windows 11 |

**Répartition du travail**

| | Côté serveurs (Aïssata) | Côté client (Aziz) |
|---|---|---|
| Machines | Les quatre VM Debian, hébergées sur son PC | Le PC Windows 11, qui joue `client1` |
| Réseau | Connexion des VM au réseau commun | Création du réseau commun et attribution des adresses |
| Configuration | Parties 1 à 3 sur `ns1`, noVNC sur `srv-web` | Lancement à distance, par SSH, des parties 4 à 6 |
| Vérification | Test du pare-feu depuis une machine hors du LAN | Tests `dig`, `ping`, SSH et noVNC de chaque partie |

Les configurations ont été appliquées par des scripts, fournis dans le dossier
[`scripts/`](scripts/). Les extraits cités dans ce rapport en proviennent.

---

## Mise en réseau des machines

### Le problème

Les VM se trouvaient chez l'une et le client chez l'autre, sur deux réseaux domestiques
différents. Or le sujet demande un **même réseau** `192.168.17.0/24`, et le DHCP de la partie 4
repose sur la diffusion (*broadcast*), qu'un routeur ne laisse pas passer.

Nous avons donc relié les cinq machines avec **ZeroTier**, qui crée un réseau local virtuel par
Internet. Il fonctionne au niveau Ethernet : les machines se comportent comme si elles étaient
branchées sur le même commutateur, et la diffusion passe.

### Préparation du client

Le poste Windows dispose de ZeroTier, de `dig` (par Ubuntu sous WSL) et d'un client SSH.
L'essai vers `8.8.8.8` vérifie seulement que `dig` fonctionne :

![Outils du client](captures/00-mise-en-reseau/01-outils-du-client.png)

### Connexion des machines

Chaque VM rejoint le réseau avec son identifiant. Le réseau est privé : une machine qui le
rejoint reste sans accès tant qu'elle n'a pas été autorisée.

```bash
sudo zerotier-cli join 08752e18b1c8836a
sudo zerotier-cli info
```

![ns1 rejoint le réseau](captures/00-mise-en-reseau/02-ns1-rejoint-le-reseau.jpg)

![srv-web rejoint le réseau](captures/00-mise-en-reseau/03-srv-web-rejoint-le-reseau.png)

![ns2 rejoint le réseau](captures/00-mise-en-reseau/04-ns2-rejoint-le-reseau.jpg)

![dhcp rejoint le réseau](captures/00-mise-en-reseau/05-dhcp-rejoint-le-reseau.jpg)

Le client a d'abord reçu l'adresse provisoire `192.168.17.200`, en attendant que Kea lui en
distribue une à la partie 4 :

![Adresse provisoire du client](captures/00-mise-en-reseau/06-client-adresse-provisoire.png)

Une fois les quatre VM autorisées, le client les joint toutes :

![Ping des serveurs, début](captures/00-mise-en-reseau/07-ping-des-serveurs-1.png)

![Ping des serveurs, fin](captures/00-mise-en-reseau/08-ping-des-serveurs-2.png)

> **Remarque sur les captures :** les commandes du client sont regroupées dans le script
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

La même requête est lancée deux fois de suite depuis le client :

```bash
dig @192.168.17.10 www.kernel.org A
```

Première requête, **1884 ms** : `ns1` ne connaît pas la réponse et doit la demander au
redirecteur.

![Première requête](captures/01-cache-recursif/01-premiere-requete.png)

Seconde requête, **15 ms** :

![Seconde requête](captures/01-cache-recursif/02-seconde-requete.png)

| Requête | Query time | Origine de la réponse |
|---|---|---|
| 1<sup>re</sup> | 1884 ms | Redirecteur, sur Internet |
| 2<sup>e</sup> | 15 ms | Cache de `ns1` |

Les 15 ms restantes correspondent au trajet entre le client et `ns1` : c'est le temps d'un
simple ping entre les deux machines. La recherche elle-même ne coûte plus rien. Le TTL du
premier enregistrement est aussi passé de 60 à 59 secondes, signe que la réponse vient du cache
et qu'elle y vieillit.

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

La syntaxe est validée avant chaque rechargement du service :

```bash
sudo named-checkconf
sudo named-checkzone groupe17.lab /etc/bind/zones/db.groupe17.lab
```

Le script qui modifie la zone en partie 5 relance cette validation. Sa capture montre la réponse
`loaded serial 2026121602` puis `OK`
([voir partie 5](#52-modification-de-la-zone-et-propagation)).

### 2.2 Tests avec dig

Chaque type d'enregistrement est interrogé depuis le client. L'indicateur `aa` (*authoritative
answer*) montre que `ns1` répond avec sa propre zone, et non depuis un cache.

![SOA et NS](captures/02-zone-directe/01-tests-dig-1.png)

![MX et TXT](captures/02-zone-directe/02-tests-dig-2.png)

![Enregistrements A et CNAME](captures/02-zone-directe/03-tests-dig-3.png)

![Fin des tests et bilan](captures/02-zone-directe/04-tests-dig-4.png)

### 2.3 Utilisation par Windows

`dig` interroge directement `ns1`. Pour que le navigateur et SSH en profitent aussi, il faut que
**Windows** utilise ce serveur. En attendant Kea, les DNS `192.168.17.10` et `192.168.17.11` ont
été saisis à la main sur la seule carte ZeroTier, avec
[`config-client.ps1`](scripts/client/config-client.ps1) : la carte Wi-Fi n'a pas été modifiée.

Windows résout alors l'alias `ssh` vers `srv-web`, puis joint la machine par son nom :

![Résolution et ping depuis Windows](captures/02-zone-directe/05-resolution-depuis-windows.png)

### 2.4 Connexion par nom en SSH

```powershell
ssh aissata@ssh.groupe17.lab
```

![Connexion SSH par nom](captures/02-zone-directe/06-connexion-ssh-par-nom.png)

L'invite finale `aissata@srv-web` confirme que l'alias mène à la bonne machine.

### 2.5 Connexion par nom en noVNC, et incident

La page `http://novnc.groupe17.lab:6080/vnc.html` s'affichait, mais la connexion échouait :

![Échec de connexion noVNC](captures/02-zone-directe/07-novnc-echec.png)

La page étant servie, le DNS et la passerelle web fonctionnaient. Le problème se situait
derrière, au niveau du bureau virtuel. Le journal du service `bureau-vnc` montrait un
redémarrage en boucle :

![Redémarrages en boucle du bureau virtuel](captures/02-zone-directe/08-journal-bureau-vnc.png)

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

![Disque de ns1 presque plein](captures/02-zone-directe/09-disque-plein-ns1.png)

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

![Connexion noVNC par nom](captures/02-zone-directe/10-connexion-novnc-par-nom.png)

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

Les six parties du sujet ont été traitées. `ns1` résout les noms d'Internet avec un cache, qui
fait passer la réponse de 1884 à 15 ms, et fait autorité sur `groupe17.lab` dans les deux sens.
Kea distribue au client son adresse, ses DNS et son domaine, ce qui permet d'écrire simplement
`srv-web`. `ns2` reçoit seul les modifications et a pris le relais pendant l'arrêt de `ns1`, sans
que le client s'en aperçoive. Enfin, les transferts sont signés, la version masquée, le port 53
fermé aux machines extérieures et les tentatives refusées journalisées.

L'incident marquant a été l'échec de noVNC. Le message du navigateur orientait vers un problème
de connexion, alors que la cause principale était un disque plein. Remonter la chaîne maillon par
maillon, du DNS à la passerelle web puis au bureau virtuel, a permis de la trouver.

Trois limites subsistent. Les quatre VM tournent sur le même PC : `ns2` protège d'une panne du
service sur `ns1`, pas d'une panne de ce PC. noVNC est servi en HTTP et n'est protégé que par le
chiffrement de ZeroTier ; un tunnel SSH, vu lors d'un TP précédent, ou du HTTPS serait préférable
ailleurs. Enfin, les journaux de requêtes enregistrent tous les noms demandés par le client, y
compris sa navigation personnelle : en situation réelle, leur accès et leur durée de conservation
devraient être encadrés.

---

## Arborescence du dépôt

```
.
├── README.md
├── captures/
│   ├── 00-mise-en-reseau/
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
