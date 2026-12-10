# Déploiement et pilotage d'un serveur DHCP Kea

> **Cours :** Services Réseaux Avancés — L3 GLSI, DGI / ESP — Année académique 2026-2027
> **Enseignant :** Dr GUEYE
> **Binôme :** Abdoul Aziz Diop & Aïssata Mbaye

---

## Sommaire

1. [Introduction](#introduction)
2. [Question 1 — Installation de Kea et configuration du subnet](#question-1--installation-de-kea-et-configuration-du-subnet)
3. [Question 2 — Validation de la syntaxe et redémarrage du service](#question-2--validation-de-la-syntaxe-et-redémarrage-du-service)
4. [Question 3 — Observation du cycle DORA avec Wireshark](#question-3--observation-du-cycle-dora-avec-wireshark)
5. [Question 4 — Vérification de la réservation par adresse MAC](#question-4--vérification-de-la-réservation-par-adresse-mac)
6. [Question 5 — Bascule vers MySQL et interrogation par l'API REST](#question-5--bascule-vers-mysql-et-interrogation-par-lapi-rest)
7. [Conclusion](#conclusion)

---

## Introduction

Ce TP consiste à déployer un serveur DHCP **Kea** et à le piloter jusqu'à son interrogation
par API. Le serveur est une machine virtuelle Debian 12 (Kea 2.2.0, MariaDB 10.11), le client
est le poste Windows hôte, et les deux communiquent par un réseau privé hôte VirtualBox.

Le rapport suit les cinq questions du sujet : configuration d'un subnet avec pool et
réservation MAC, validation de la configuration, observation du cycle DORA à la capture
réseau, vérification de la réservation, puis bascule du stockage des baux vers MySQL et
lecture de ces baux par l'API REST.

**Plan d'adressage retenu**

| Élément | Valeur |
|---|---|
| Réseau | `192.168.10.0/24` |
| Serveur (interface `enp0s8`) | `192.168.10.1` |
| Pool distribué | `192.168.10.100` – `192.168.10.200` |
| Adresse réservée (hors pool) | `192.168.10.50` |
| MAC réservée | `0a:00:27:00:00:0d` |
| Durée de bail | 3600 s (renouvellement 900 s, rebind 1800 s) |

---

## Question 1 — Installation de Kea et configuration du subnet

> *Installer `kea-dhcp4-server` et configurer un subnet avec un pool et une réservation par
> adresse MAC.*

### 1.1 Préparation du réseau

Premier obstacle : le serveur DHCP intégré à VirtualBox répondait sur le réseau Host-Only à la
place de Kea. Deux serveurs DHCP sur le même segment se seraient concurrencés, et c'est celui
de VirtualBox qui aurait servi le client. Il fallait donc le désactiver avant toute chose.

Le gestionnaire de VirtualBox confirme que le réseau Host-Only dispose bien de son propre
serveur DHCP, actif :

![Serveur DHCP de VirtualBox actif](captures/q1-installation-configuration/01-dhcp-virtualbox-actif.png)

En ligne de commande, `Enabled: Yes` donne le même constat :

```bat
"C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" list dhcpservers
```

![Serveur DHCP VirtualBox — Enabled: Yes](captures/q1-installation-configuration/02-dhcpserver-enabled-yes.png)

Désactivation, puis relecture de l'état. `Enabled` est passé à `No` :

```bat
"C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" dhcpserver modify ^
  --network="HostInterfaceNetworking-VirtualBox Host-Only Ethernet Adapter" --disable
```

![Serveur DHCP VirtualBox désactivé](captures/q1-installation-configuration/03-dhcpserver-desactive.png)

La machine virtuelle est équipée de deux cartes réseau, chacune avec un rôle distinct. La
première, en NAT, sert uniquement à l'accès Internet de la VM (installation des paquets) :

![Carte 1 en NAT](captures/q1-installation-configuration/04-carte1-nat.png)

La seconde est placée en réseau privé hôte, sur le même adaptateur que le poste Windows :
c'est sur ce segment que le DHCP sera rendu.

![Carte 2 en réseau privé hôte](captures/q1-installation-configuration/05-carte2-reseau-prive-hote.png)

Côté Debian, les deux interfaces correspondantes sont bien présentes et actives, mais `enp0s8`
n'a encore aucune adresse IPv4 :

```bash
ip a
ip -br a
```

![Interfaces actives, enp0s8 sans adresse](captures/q1-installation-configuration/06-interfaces-sans-adresse.png)

Le serveur a besoin d'une adresse fixe sur ce segment, puisque c'est lui qui en sera la
passerelle annoncée. On lui attribue `192.168.10.1/24` :

```bash
sudo ip addr add 192.168.10.1/24 dev enp0s8
sudo ip link set enp0s8 up
ip -4 -br a
```

![Adresse attribuée à enp0s8](captures/q1-installation-configuration/07-adresse-enp0s8.png)

### 1.2 Installation

Trois paquets sont installés en une fois : le serveur DHCP lui-même, l'outil `kea-admin` qui
servira à initialiser la base à la question 5, et MariaDB qui l'hébergera.

```bash
sudo apt install kea-dhcp4-server kea-admin mariadb-server
```

![Installation de Kea et de MariaDB](captures/q1-installation-configuration/08-installation-kea-mariadb.jpg)

### 1.3 Configuration

Le fichier d'origine est d'abord sauvegardé, afin de pouvoir y revenir en cas d'erreur :

```bash
cd /etc/kea
sudo cp kea-dhcp4.conf kea-dhcp4.conf.old
```

Le fichier `/etc/kea/kea-dhcp4.conf` est ensuite repris section par section.

**L'interface d'écoute.** Kea ne doit répondre que sur le réseau privé hôte, jamais sur la
carte NAT :

![Interface d'écoute dans la configuration](captures/q1-installation-configuration/09-conf-interface.png)

**Les durées de bail et le subnet.** Le bail dure 3600 s ; le client tentera de le renouveler
au bout de 900 s (`renew-timer`) et cherchera un autre serveur au bout de 1800 s
(`rebind-timer`). Le subnet `192.168.10.0/24` distribue le pool `.100` à `.200`.

![Durées de bail et déclaration du subnet](captures/q1-installation-configuration/10-conf-bail-et-subnet.png)

**Les options et la réservation.** Le serveur annonce la passerelle `192.168.10.1`, les DNS
`1.1.1.1` et `8.8.8.8`, et le domaine `glsi.local`. La réservation associe la MAC
`0a:00:27:00:00:0d` — celle de la carte Ethernet 3 du poste Windows — à l'adresse
`192.168.10.50`, avec le nom d'hôte `windows-client`.

![Options DHCP et réservation par MAC](captures/q1-installation-configuration/11-conf-options-et-reservation.png)

> **Point important :** l'adresse réservée `192.168.10.50` est **en dehors du pool**
> `.100`–`.200`. C'est la règle à respecter, sans quoi Kea pourrait attribuer cette même
> adresse à une autre machine avant que le poste réservé ne la demande.

> **Remarque sur la capture :** le bloc `lease-database` y apparaît déjà en `mysql`. Cette
> copie d'écran a été prise après la bascule réalisée à la question 5 ; à ce stade du TP, le
> backend était encore `memfile`.

---

## Question 2 — Validation de la syntaxe et redémarrage du service

> *Valider la syntaxe (`kea-dhcp4 -t`) puis redémarrer le service.*

Kea refuse de démarrer sur un fichier JSON invalide, et une simple virgule manquante suffit.
La validation hors ligne évite de couper le service pour rien : elle relit la configuration
sans toucher au serveur en cours d'exécution.

```bash
sudo kea-dhcp4 -t /etc/kea/kea-dhcp4.conf
sudo systemctl restart kea-dhcp4-server
```

La validation ne renvoie aucune erreur. Elle confirme au passage que Kea écoute sur `enp0s8`
et que le subnet `192.168.10.0/24` est pris en compte avec les temporisations attendues
(t1 = 900, t2 = 1800, valid-lifetime = 3600) :

![Validation de la configuration](captures/q2-validation-redemarrage/01-validation-syntaxe.png)

Le service est ensuite interrogé : il est `active (running)` et activé au démarrage.

```bash
systemctl status kea-dhcp4-server --no-pager
```

![Statut du service kea-dhcp4-server](captures/q2-validation-redemarrage/02-statut-service.png)

---

## Question 3 — Observation du cycle DORA avec Wireshark

> *Provoquer une demande d'adresse depuis le client et observer le cycle DORA avec Wireshark.*

### 3.1 État initial du client

Wireshark est installé sur Windows, et la capture lancée sur l'interface Ethernet 3
(VirtualBox Host-Only) avec le filtre `bootp`.

Avant toute demande, la carte ne porte qu'une adresse `169.254.147.112` et n'a pas de
passerelle : c'est une adresse **APIPA** (Automatic Private IP Addressing), que Windows s'attribue lui-même faute de réponse
DHCP. Elle confirme qu'aucun serveur ne sert encore ce segment.

```bat
ipconfig /all
```

![Client sans adresse DHCP](captures/q3-cycle-dora/01-client-sans-adresse.png)

### 3.2 Incident : aucune réponse du serveur

Au premier essai, Wireshark n'affichait que des **Discover**, sans aucun **Offer**. Le
diagnostic a été mené depuis le serveur, pour déterminer si les requêtes y parvenaient :

```bash
sudo tcpdump -i enp0s8 -n port 67 or port 68
```

![tcpdump : requêtes reçues, aucune réponse](captures/q3-cycle-dora/02-tcpdump-requetes-sans-reponse.png)

Les requêtes de la MAC `0a:00:27:00:00:0d` arrivent bien au serveur, mais rien n'en repart :
le problème est donc chez Kea, pas sur le réseau. Le journal du service donne la cause :

```bash
journalctl -u kea-dhcp4-server
```

```
DHCPSRV_OPEN_SOCKET_FAIL: the interface enp0s8 has no IPv4 addresses configured
```

Kea avait démarré **avant** que `enp0s8` ne reçoive son adresse, et n'avait donc ouvert aucune
socket d'écoute. L'adresse ayant été posée à la main, elle n'avait pas survécu au
redémarrage de la machine. Après l'avoir remise et relancé le service, le journal affiche
`listening on interface enp0s8`.

### 3.3 Résultat

Après correction, les quatre paquets du cycle apparaissent, tous porteurs du même identifiant
de transaction `0x2ad5fffb` :

| Paquet | Émetteur | Destination |
|---|---|---|
| **D**iscover | Client | `255.255.255.255` (diffusion) |
| **O**ffer | Serveur | `192.168.10.50` |
| **R**equest | Client | `255.255.255.255` (diffusion) |
| **A**CK | Serveur | `192.168.10.50` |

![Cycle DORA capturé dans Wireshark](captures/q3-cycle-dora/03-cycle-dora-wireshark.png)

Le détail de l'Offer est la preuve attendue : le champ *Your (client) IP address* vaut
`192.168.10.50` et *Client MAC address* vaut `0a:00:27:00:00:0d`. Le serveur propose donc bien
l'adresse réservée à la machine visée par la réservation.

![Détail du paquet Offer](captures/q3-cycle-dora/04-detail-du-offer.png)

---

## Question 4 — Vérification de la réservation par adresse MAC

> *Vérifier que le poste dont la MAC est réservée reçoit systématiquement l'adresse fixée.*

Une attribution correcte peut relever du hasard : si le pool est libre, le serveur peut
reproduire la même adresse plusieurs fois de suite sans qu'une réservation soit en cause. La
demande a donc été répétée à plusieurs reprises, par `ipconfig /release` puis
`ipconfig /renew`, ainsi que par désactivation et réactivation de la carte.

Premier bail obtenu, à 21:22:09 :

![Premier bail](captures/q4-reservation/01-premier-bail.png)

Second bail, obtenu à 21:37:50 après une nouvelle demande :

![Second bail](captures/q4-reservation/02-second-bail.png)

Les deux captures montrent des baux distincts, mais des paramètres identiques : adresse
`192.168.10.50`, masque `255.255.255.0`, passerelle et serveur DHCP `192.168.10.1`, DNS
`1.1.1.1` et `8.8.8.8`, suffixe `glsi.local`. La réservation est donc bien respectée à chaque
demande.

---

## Question 5 — Bascule vers MySQL et interrogation par l'API REST

> *Basculer le backend vers MySQL (`kea-admin db-init`) et interroger les baux via l'API REST
> (`lease4-get-all`).*

Par défaut, Kea conserve les baux dans un fichier (`memfile`). Les stocker dans une base
permet de les interroger en SQL et de les partager entre plusieurs serveurs.

### 5.1 Création de la base et bascule du backend

Création de la base de données depuis MariaDB :

```sql
sudo mariadb
create database kea;
```

![Création de la base kea](captures/q5-mysql-et-api/01-creation-base.jpg)

Création d'un utilisateur dédié, avec les droits limités à cette seule base :

```sql
create user 'kea'@'localhost' identified by 'passer123';
grant all privileges on kea.* to 'kea'@'localhost';
flush privileges;
```

![Création de l'utilisateur kea](captures/q5-mysql-et-api/02-creation-utilisateur.jpg)

Le schéma de Kea contient des fonctions stockées, que MariaDB refuse de créer par défaut
lorsque la journalisation binaire est active. L'autorisation est donnée avant l'initialisation :

```sql
set global log_bin_trust_function_creators = 1;
```

![Autorisation de création des fonctions](captures/q5-mysql-et-api/03-log-bin-trust.jpg)

Le schéma est ensuite créé par l'outil `kea-admin`. L'opération se termine avec le statut `0`
et la version de schéma `14.0` ; `show tables;` liste 54 tables, dont `lease4`.

```bash
sudo kea-admin db-init mysql -u kea -p 'passer123' -n kea
```

![Initialisation du schéma](captures/q5-mysql-et-api/04-db-init.jpg)

Le bloc `lease-database` de `kea-dhcp4.conf` passe alors de `memfile` à `mysql` :

![Bloc lease-database en mysql](captures/q5-mysql-et-api/05-conf-lease-database-mysql.png)

Après une nouvelle demande du client, le bail est bien enregistré en base — adresse
`192.168.10.50`, MAC `0A002700000D`, nom d'hôte `windows-client.`, expiration une heure après
l'obtention :

```bash
sudo mariadb kea -e "select inet_ntoa(address), hex(hwaddr), hostname, expire from lease4;"
```

![Contenu de la table lease4](captures/q5-mysql-et-api/06-table-lease4.png)

### 5.2 Activation de l'API REST

La commande `lease4-get-all` n'est pas native : elle est fournie par la bibliothèque de hooks
`lease_cmds`, qu'il faut d'abord localiser puis charger.

```bash
find / -name "libdhcp_lease_cmds.so" 2>/dev/null
```

![Localisation de la bibliothèque lease_cmds](captures/q5-mysql-et-api/07-recherche-lease-cmds.png)

Deux ajouts sont faits dans le bloc `Dhcp4` : le `control-socket`, par lequel Kea recevra les
commandes, et la bibliothèque dans `hooks-libraries`.

![Socket de contrôle et bibliothèque de hooks](captures/q5-mysql-et-api/08-conf-socket-et-hooks.png)

La validation confirme que le fichier reste correct et que la bibliothèque se charge sans
erreur :

```bash
sudo kea-dhcp4 -t /etc/kea/kea-dhcp4.conf
```

![Validation avec les hooks chargés](captures/q5-mysql-et-api/09-validation-avec-hooks.png)

Le socket de contrôle est un socket Unix, inaccessible depuis le réseau. L'agent
`kea-ctrl-agent` fait le lien entre HTTP et ce socket :

```bash
sudo apt install kea-ctrl-agent
```

![Installation de l'agent de contrôle](captures/q5-mysql-et-api/10-installation-ctrl-agent.png)

Sa configuration est vérifiée : écoute sur `127.0.0.1` port `8000`, et transmission vers le
socket `/run/kea/kea4-ctrl-socket`.

```bash
sudo grep -E "http-host|http-port|socket-name" /etc/kea/kea-ctrl-agent.conf
```

![Configuration de l'agent](captures/q5-mysql-et-api/11-conf-agent.png)

Les deux services sont relancés, puis leur état confirmé :

```bash
sudo systemctl restart kea-dhcp4-server
sudo systemctl enable --now kea-dhcp4-server
systemctl is-active kea-dhcp4-server kea-ctrl-agent
```

![Les deux services actifs](captures/q5-mysql-et-api/12-services-actifs.png)

La présence du socket dans `/run/kea` confirme que Kea l'a bien créé au démarrage :

```bash
ls -l /run/kea
```

![Socket de contrôle créé](captures/q5-mysql-et-api/13-socket-de-controle.png)

### 5.3 Interrogation des baux

La requête est lancée depuis le serveur lui-même, l'agent n'écoutant que sur `127.0.0.1` :

```bash
curl -s -X POST -H "Content-Type: application/json" \
  -d '{"command":"lease4-get-all","service":["dhcp4"]}' \
  http://127.0.0.1:8000/ | python3 -m json.tool
```

![Réponse de lease4-get-all](captures/q5-mysql-et-api/14-lease4-get-all.png)

La réponse porte `"result": 0` et `1 IPv4 lease(s) found`. Le bail renvoyé est celui du client
réservé : `ip-address` `192.168.10.50`, `hw-address` `0a:00:27:00:00:0d`, `hostname`
`windows-client.`, `subnet-id` 1, `valid-lft` 3600.

Ces valeurs sont identiques à celles lues directement dans MySQL : l'API et la base décrivent
le même bail, ce qui confirme que le backend a bien basculé.

---

## Conclusion

Les cinq questions du sujet ont été traitées. Le serveur Kea distribue le subnet
`192.168.10.0/24` avec le pool `.100`–`.200` et une réservation liant la MAC
`0a:00:27:00:00:0d` à `192.168.10.50`, hors pool. La capture Wireshark a montré le cycle
Discover / Offer / Request / ACK avec l'adresse réservée dès l'Offer, et le poste Windows a
reçu cette même adresse à chaque nouvelle demande. Après la bascule vers MySQL, le bail
apparaît aussi bien dans la table `lease4` que dans la réponse de `lease4-get-all`.

L'incident marquant a été l'absence de réponse du serveur, causée par un démarrage de Kea
antérieur à l'attribution de l'adresse de `enp0s8` : l'ordre de démarrage compte autant que la
configuration elle-même. Le diagnostic a tenu à l'enchaînement `tcpdump` puis `journalctl`, qui
a permis de distinguer un problème réseau d'un problème de service.

Deux limites subsistent. Le mot de passe de l'utilisateur MySQL figure en clair dans
`kea-dhcp4.conf`, ce qui suppose au minimum de restreindre les droits de lecture sur ce
fichier. Et l'adresse de `enp0s8`, posée par `ip addr add`, ne survit pas à un redémarrage :
une configuration permanente éviterait que l'incident de la question 3 ne se reproduise.

---

## Arborescence du dépôt

```
.
├── README.md
└── captures/
    ├── q1-installation-configuration/
    ├── q2-validation-redemarrage/
    ├── q3-cycle-dora/
    ├── q4-reservation/
    └── q5-mysql-et-api/
```
