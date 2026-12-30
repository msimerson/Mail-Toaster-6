
## FUTURE

refer to [https://github.com/msimerson/Mail-Toaster-6/commits/master](https://github.com/msimerson/Mail-Toaster-6/commits/master)

## 2026-12

- jails: disable the FreeBSD-base repo, a jail cannot upgrade base packages
- host: sshguard watches auth.log only #767
- base: upgrade pkgbase bases built by bsdinstall from the host
- base: upgrade pkgbase packages from the host #765
- tachyon: install and update with /usr/local/sbin/tachyon-update.sh [version]
- base: skip bsd_cache setup while building base
- elasticsearch: run on the package's JDK
- elasticsearch: add ES port's native library options to jvm.options
- host: warn and pause when PUBLIC_IP6 is not assigned to the public NIC
- bsd_cache: 3s proxy_connect_timeout, an unreachable upstream address fails over quickly

## 2026-11

- letsencrypt: haproxy and haraka hooks keep the private key out of a predictable /tmp
- le: an unedited installed hook is replaced, an edited one is warned about
- util: refuse to write or copy through a symlink that leads out of a jail's files
- php: replaces php7, nginx + PHP-FPM for many sites
- mysql: safer preservation of TOASTER_MYSQL_PASS
- haraka: deliver authenticated mail to vpopmail aliases (smtp_forward enable_outbound=true)
- haraka: defer the second route of an inbound alias + mailbox message (qmail-deliverable split=defer)
- haraka: create dkim.ini with signing enabled; publish config/dkim/<domain>/dns before reprovisioning
- haraka: set config/me to the toaster hostname
- vpopmail: deliverabled and vpopmaild run scripts exec without a pipe
- haraka: let php and wordpress jails relay
- nginx: server blocks return 404 for dotfiles, .well-known excepted
- rspamd: keep the admin's config across a reprovision
- haraka: create and rotate maillog and haraka.log as 640
- mariadb: upgrade to 12.3 LTS, snapshot data before the upgrade, run mariadb-upgrade
- mysql: drop innodb_file_per_table and innodb_checksum_algorithm=none from extra.cnf
- clamav: unofficial sigs install gsed, which the script requires on FreeBSD
- clamav: unofficial sigs and fangfrisch write to /data/db, where clamd loads them
- clamav: fangfrisch installs py-sqlite3 for the default python, py39 is gone
- clamav: fangfrisch config and db in /data, refreshed by cron, only keyless providers on
- TOASTER_PKG_EXTRA adds custom pkg repos to host & jails (#745)

## 2026-10

- nginx: log to /data/log, TOASTER_NGINX_LOG_FORMAT (#736)
- php-fpm: log to /data/log (#736)
- NEWSYSLOG_COMPRESSION_METHOD picks log compression on Fbsd 15+ (#735)
- test: provision stub defaults stay off the live toaster dirs
- test: shared provision test helper, ~20% faster
- mta: preserve an edited pf.conf.d/rdr.conf on rebuild
- pf.conf.d: keep the old copy when a rule in it was not adopted
- elasticsearch, unifi: mount fdescfs and procfs via jail params
- haproxy: remove OCSP stapling, Let's Encrypt ended OCSP
- tls: shared cert installer, private keys no longer world-readable
- postfix, dovecot: TLS certs named for TOASTER_HOSTNAME
- haraka: allow modern-syslog install script, npm 12 blocks it (#726)
- tachyon: new provisioner, the successor to snappymail

## 2026-08

- bsd_cache: correctly disable the direct pkg repo
- host: read syslogd_flags from /etc/rc.conf
- base: jails get minimal /etc/hosts w/IPv6
- host: syslogd binds the jail IPv6 address when present
- jail: rename get_jail_ip to get_jail_ip4
- perf(test): source the assertion libraries once, scripts once per file
- nginx: add nginx_listen(), emitting IPv4 and IPv6 listen directives
- refactor(net): build clean on IPv4-only, v6-only, and dual-stack
- jail: rename get_jail_ip to get_jail_ip4, get_jail_ip remains as an alias
- host: pf.conf gains ext_if6, each family NATs on its own default route NIC
- host: ntp rule covers every public NIC, not just the IPv4 one
- host: ssh rate limit applies on every interface, jail and loopback sources exempt
- mt: unprovision removes the jail's /etc/mail-toaster/<jail> control files
- linux jails: rc.d/linux mounts /compat/linux inside the jail
- dma: create /var/spool/dma when the port has not
- mt: jail control files move to /etc/mail-toaster/<jail>
- mt: one /etc/mail-toaster/pfrule.sh serves every jail
- pfrule: resolve rules under $MT6_ETC/<jail>/pf.conf.d
- pfrule: accept the jail name as an argument, decouple from $0
- pfrule: validate the operation and jail name
- test: run test/contrib/*.bats in CI and test/run.sh
- haraka: enable watch and p0f by append
- mta: install dma when absent, ssmtp is now opt-in
- mta: write dma.conf beside the installed dma, base or port
- mt: MASQUERADE appends to the dma.conf that exists, if any
- mt: store_config keeps a dated backup of updated configs
- mt: jail.conf.d entries update when unedited, report when they don't
- mt: report a jail.conf left behind by a path change
- mt: add get_jail_host_etc, naming the control files the host reads per jail
- base: mount.devfs instead of an fstab, drop its unused pf rules
- mt: fail early with instructions when /usr/ports is empty
- mt: route jail data paths through get_jail_data()
- mt: use $STAGE_MNT instead of re-deriving it from $ZFS_JAIL_MNT
- postfix, sphinxsearch, mailman: correct /data paths missing the jail name
- rsnapshot, borg: call tell_status, not tell-status
- borg: unquote the ssh key glob so cp copies the keys
- haproxy: bind per address family the host has, drop `v4v6`
- config: mv config into ./conf.d/
- config: split service portions into $service.conf files
- config: tighten up perms on .mt6 files
- mysql: drop vestigial SQUIRREL_SQL/ROUNDCUBE_SQL guard
- config: move jail-private defaults into their provision script
- spamassassin: drop redundant MAXMIND_LICENSE_KEY check, RELAY_COUNTRY always builds
- unifi: mint UNIFI_MONGODB_DSN once into conf.d/unifi.conf, when mongodb runs
- network: get_public_ip4/6 no longer overwrite a configured PUBLIC_IP4/6
- dns: install_access_conf finds its own public IP, omits the entry when absent
- mt: store_config gains "update", reinstalls a config the admin has not edited
- dns: forward, stub and control conf templates now update
- mt: tell_settings redacts credentials, tolerates an unused prefix

## 2026-07

- postfix: smtps -> submissions #670
- le: added postfix script #679
- various: use new TOASTER_MSA settings
- haraka: provide IPv4 only config when no IPv6 #668
- spamassassin: enabled build w/o geoip
- mt: improve fs [un]mount #656, #657

## 2026-06

- base: added pkgbase support
- dma: add support for local (port/package) install
- haraka: use git directly, vs NPM's goofiness
- roundcube: update for version 1.7.0
- mongodb: fix newsyslog path to pid file
- mt: fix version reporting

## 2026-04

- mt: stage_setup_tls, deploy certs to correct filename
- mt: add sed_inplace, stop ci failures due to linux/bsd sed
- config: add note in m-t.conf for where to find more settings
- host: disable IPv6 DAD
- mysql: reduce innodb buffer size on system with < 8GB of RAM
- network: added install_acme_ms (for installing per-jail acme)
  - get_public_ip -> get_public_ip4 & get_public_ip6
- nictool: bumped install version to 2.40
- qmail
  - configure listener for IPv4 and IPv6
  - ./qmail/run.sh -> ./include/qmail.sh
  - refactored supervisor script generation
- unifi: install pf rule for acme and config ext Mongo
- vpopmail: remove qmailadmin SPAM_COMMAND
- vpopmail: build updates
- vpopmail: replace lighttpd with nginx
- webmail: when nginx is the proxy...
  - use ACME module for TLS
  - proxy websockets to /watch
  - overhaul the index page, card based with buttons for admin
  - password protect the admin routes (haproxy & nginx)
  - add CSP & XSS protection
- unifi: configure external mongodb when UNIFI_MONGODB_DSN
- ci: added minimal permissions
- ci: enabled FreeBSD basic tests
- ci: set of kcov testing and codecov reporting
- consistency: always quote variables, explicit exit codes
- contrib/exorcise_maildrop: add -n dry-run mode
- test: expanded ./test/mail-toaster.bats
- test: added ./test/provision/*.bats

## 2026-03

- feat(dns): add forward and stub.conf
- feat(haraka): allow specifying a version of Haraka
- feat(haraka): enable LMTP to dovecot for new installs
- feat(fstab_add_mount): added
- fix(mailfilter): remove most of it, so maildrop sometimes works
- feat(test/run.sh): run a single script
- feat(rspamd): configure virustotal & metadefender if API key set
- change(haproxy): updated the ssl ciphers & suites
- change(NTP): switch default server to chrony
- change(spamassassin): updated TxRep/AWL/userpref SQL
  - enable build options for DMARC & RELAY_COUNTRY
  - inline SQL for tables, no longer installed
- change(snappymail): php8.2 -> 8.3
- maildrop: install from package (TODO: test)
- change: refactored mail-toaster.sh into test covered modules
  - config, jail, network, util, zfs
- test: added more tests to other modules

## 2022-05

### Feature

Run a local nginx server in proxy mode that caches pkg and freebsd-update files. This has the most potential for time (and bandwidth) savings when managing a bunch of jails, reducing the need to wait for packagesite.pkg to download within each jail.

#### Changes

Currently the nginx config has the http block in /data/etc/nginx.conf and part of the server config in /data/etc/nginx-locations.conf. This lacks the flexibility to have more than one server block. In a nod towards the trend of having local configs in conf.d dirs, this PR does the same for nginx server configs.

- nginx: move nginx configs into /data/etc/nginx/
- nginx: put server declarations in etc/nginx/server.d
- ngnix: add configure_nginx_server_d()
- mt: skip fetching latest provision files when running from git
    + dev feature, easier to test feature branches
- haproxy: add send-proxy to nagios backend
- horde: broken, no more PHP 7.4, needs attention
- host: support git updates for /usr/ports
- rainloop: update PHP to 8.1
- roundcube: install plugins: contextmenu html5_notifier larry
- mediawiki: bump ver to 1.39, PHP version to 8.2


## 2021-q3

- rename vim-console -> vim
- unifi: install v5 -> v6
- unifi: preinstall snappyjava (dep) (#485)


## 2021-q2

- dovecot: improve grep regex that detects SQL conversion (#484)
- Disable redundant backups in jails (#480)
- Fix jail.conf updating for common-prefixed jail names (#479)
+ clamav: if installing nrpe, also configure it
+ knot: install knot v3, add NRPE install
+ php7: v7.2 -> v7.4
- rspamd: add env.RSPAMD_SYSLOG to control log dest (#477)


## 2021-q1

- Fix timezone detection (#472)
- Fixed roundcube php.ini customizations (#473)
- Fix service nginx restart to run in staged jail (#475)
- Fix php_fpm restart to run in staged jail (#474)
- wp: create link within stage jail (#470)
- cannot create outside it as the path does not exist
* mt: mysql defaults to enabled #468
* rainloop: update PHP to 7.3, add simplexml
* roundcube: update PHP to 7.4
* test: update runner to FreeBSD 12.2
* squirrelmail: php73 -> 7.4
* dovecot: handle quota value of NOQUOTA
* gitlab: re-enable sqwebmail build
* lighttpd: fixup state_dir
* spamassassin: install sample .cf files
* mysql: use .mysql_secret file to detect (re)install
* rainloop: fix include add when version has patch suffix
* spama: default RELAY_COUNTRY to off unless MM License
* base: fix cron job logic
* es: fix typo in path


## 2020-q4

- dovecot: passdb/userdb switch from vpopmail -> sql (#467)
- es: install beats for cluster monitoring (#466)
- vpopmail: fix ipv6 config for lighttpd (#465)
- clamav-unofficial: update to 7.2.1, nsd default config (#464)
+ whmcs: fix typo, update PHP to 7.4 #463
+ clamav: update unofficial to 7.2
+ nsd: install default nsd.conf when staging
+ haraka: update node 10 -> 12
- dns: add local-zone: typetransparent declaration (#460)
- mongo: enable sysvipc #462
- GitHub actions replace travis #461
- port mongodb.conf is now suffixed with sample #459
- mongo: check & set vm.max_wired if needed #457
* consistent use of `_j`


## 2020-q3

- gitlab: remove geoip build (now requires account creds)
- vim: change default theme to be more readable (#454)
* roundcube: curl needs to send init request with proxy proto #453
* base: add libxml2 to auto-security-update packages
* vmware: update version to 12.1p2
* host: enable pkg audit in jails
* mt: run pkg audit on host for newly provisioned jails
* base: auto-upgrades, move list into variable, so it can be more easily updated with CLI tools

- haproxy: replace deprecated reqirep with http-request (#450)
* haraka: install haraka-plugin-dmarc-perl
* mongodb: install version 4.2 (was 3.4) #449

## 2020-q2

- rspamd: bind to IPv4 and IPv6
+ rainloop: fix version detection #443
+ squirrelcart: fix image location
+ wordpress: php 7.2 -> 7.4
+ elastic: version 6 -> v7
- change rspamd worker bind socket to ipv4 (#442)
- wp: add php-json module (#441)

## 2020-03

- clamav: install gtar, for unofficial
- borg: use python 37

## 2020-02

- haproxy/nginx: use proxy protocol (was x-forwarded-for) (#394)
- haproxy: support building against openssl 1.1.1 (adds TLS 1.3 support)
- nginx: update newsyslog path to nginx logs (#440)
+ mysql: better "already installed" detection
- geoip: prompt for license key
- geoip: add support for geoipupdate
- mysql: remove extra quotes (#438)
- clamav: update unofficial to 7.0.1 (#436)
- Rspamd: disable syslog logging (broken upstream) (#435)
+ rspamd: disable syslog until unbroken upstream
+ base: add pkg & sudo to list of ports to autoupgrade
- Mariadb upgrade to 10.4 #434


## 2020-01

- raise mt6-update to keep in scope (#431)
* mysql: quote the password, JIC
* whmcs: create basic location config if missing

- mysql provision with root password (#430)
+ mysql: on new provision, store and set root password
* mysql: use include/mysql functions everywhere
* remove unnecessary quotes
* dspam: test on port 2424 where dpsam now listens
* roundcube: if smtp_port is 587, update to 465
* spamassassin: SQL fixes
* mt.sh: change perms to 600 on m-t.conf
* mysql: prefer .my.cnf and .mylogin.cnf over CLI password
- geoip: install node 12 (was 8)


## 2019-12

- mt: when enabled, add automount config for ports and/or pkg cache (#428)
- dcc: update for new path (port change) (#427)
- add MT version check (#426)
- postfix + dkim improvements (#424)
- postfix: add default config for dkim (#423)
- Update issue templates
- promote postfix to VM list (#421)
* get_jail_ip(6) will try DNS now, for local/custom build scripts
* add TOASTER_MSA, to choose a local MSA other than haraka
- add nagios & borg provision scripts #420
* clamav: update unofficial to 6.1.1 #419
* haraka: improve avg provision logic
* test: update freebsd VM version
* shellcheck: add .shellcheckrc


## 2019-11

- sqwebmail: remove pkg install (no longer built)
- add build scripts for Ghost & Jekyll (#418)
- dmarc: use correct path for rc.local (#417)
- base: update renamed periodic.conf setting (#416)
- tinydns: provision IPv6 tinydns/axfrdns servers (#415)
- add DEVELOP.md #414


## 2019-10

- spamassassin: set port build options
- dcc: set the port build options #411
- rename provision-* files provision/*.sh #410
- rename provision files with - to _ #409
- grafana: install v6 (was v5) #409


## 2019-09

- ES: updates for v6 install #408
- move provision files into provision dir #406
- dmarc: add periodic receive task #405
- mediawiki: remove php suffix from port name #405
- mysql: add mysql_optfile to /etc/rc.conf #405
- rainloop: fail build if port install fails #405
- roundcube: if mysql connect fails, warn and proceed #405
- rspamd: update dcc plugin config syntax #405
- squirrelmail: create missing /data/pref directory #405
- whmcs: update PHP to v7.2 #405
- wordpress: fail build if port install fails #405


## 2019-08

- haraka: install node 10 (was 8) #404
- haraka: only enable AVG if the jail is running #404
- clamav: update unofficial version  5.6.2 -> 6.1.0 #404
- mysql: install when any MYSQL option enabled #404
- spamassassin: remove dcc package install #404
- dcc: port install (was pkg), path to dcc_conf #404
- unifi: update to mongo 3.6 #402

## 2019-07

- fix: python not found during compilation #400

## 2019-05

- haraka: install node 10 (was 8) #399
- haraka: only enable AVG if the jail is running #399
- elastic: make upgrading smoother #399

## 2019-04

- haraka: install python2 (required by nan) #398
- add Mail::Dmarc service #397

## 2019-03

- haraka: enable spf [relay]context=myself #396
- dovecot: update comments in config #395
- rainloop & roundcube: use port 465 for submission #393

## 2019-02

- squirrelmail: use /data/pref for pref storage (same as migration docs, other uses) #392
- spamassassin: install p5-GeoIP2 (was p5-Geo-IP) #391
- horde: update to PHP 7.2 #385

## 2018-12

- nictool: skip SQL setup on upgrade #384
- update mysql version 5.6 -> 5.7 #383
- influx: give some more time to start #382
- haraka: update plugin names of geoip, p0f, qmail-deliv #381
- clamav: update unofficial 5.4.1 -> 5.6.2 #374
- haproxy: add grafana support #374
- roundcube: apply customizations to php.ini (needs testing) #374
- webmail: show/hide services based on availability, fixes #261 #374
- webmail: back up index.html and install new one #374
- webmail: remove recursive checks #374
- haproxy: add rule for vqadmin #374
- rainloop: chown after last file installed #374
- Create folder for sphinx and use mariadb client for vpopmail #373

## 2018-11

- host: check that timezone is set #370
- update wordpress using recipes #367
- influx: only create dirs when missing #366
- unifi: specify mongodb version (port renamed) #366

## 2018-10

- use ipinfo.io instead of freegeoip (deprecated) #365

## 2018-09

- mediawiki: update to 1.31 #363

## 2018-08

- when enabled, install qmHandle in vpopmail jail #362
- haproxy: remove -devel (1.8 is released now) #361
- roundcube: update path to nginx mime.types file #361
- nginx: enable gzip compression #361
- roundcube: add ROUNDCUBE_DEFAULT_HOST option #359
- vpopmail: quota_report: update company name #359
- vpopmail: quota_report: send to users by default #359
- vpopmail: remove -v option (only log errors) #359
- rspamd: store redis settings in redis.conf #358
- mariadb: Upgrade to current stable 10.3 #357
- dhcp: update to version 4.4 #356
- grafana: fix typo mdkir #356
- perl ports build fix #356

## 2018-07

- squirrelmail: php 72 mcrypt -> pecl-mcrypt #355

## 2018-06

- update roundcube & squirrelmail due to -phpVV rename #354
- roundcube: enable managesieve plugin #352
- create /etc/ssl/private when missing #353
- dovecot: update config for 2.3 #351
- fix sed match to enable newsyslog #350
- haproxy: fix for OCSP stapling #349
- shellcheck: disable 2038 #348
- fix PHP timezone setting #347

## 2018-04

- Fix for new naming of pear and pecl packages #341
- grafana: install v5 #343
- narrow IP6 host mask #340

## 2018-03

- es: add v6 support #337
- Mariadb update to 10.2 #334

## 2018-02

- Fix vimrc path and overwrite default vimrc #335
- recipes for influxdb, statsd, telegraf #330
- install just grafana #329
- spamassassin: disable sought rules #328
- Haraka: store git co of Haraka to /root (vs /tmp) #327
- vpopmail: more reliably add vpopmail settings when missing #326
- postfix: preserve /etc/aliases #326

## 2018-01

- smf: add PHP filter module #325
- haraka: assure bash is installed (if not in base) #323
- port rename vim-lite -> vim-console #321
- geoip: work around npm attempts to be clever #321
- mediawiki: working php7 install support #321
- smf: update smf version to 2.0.15 #321
- squirrelcart: php 7.2 -> 7.1, for now #321
- squirrelcart: preserve store logo #321
- nsd: newly added #321
- knot: preserve sys users & start sshd #321
- nictool: preserve system users #321
- es: update where mem settings are set #321
- haproxy: install -devel with HTTP2 support #321
- mt.sh: consistently quote strings in case statement #321
- monitor: configure nrpe3 now #321
- postfix + opendkim #320
- haraka: Helo checks error in logging #317

## 2017-12

- Nrpe3 and PHP 7.2 updates #316
- use PHP 7.2 where supported #313
- fix unbound TXT record quoting syntax #311
- letsencrypt: update htdocs dir to match nginx config #310
- haraka: enable newsyslog (log rotation) #309
- geoip: install npm3 (and node 6) to get node LTS #308
- haproxy: fix condition that chooses libressl option #308
- haraka: install python meta port #308
- roundcube: fix sed command for updating smtp_server #308
- tinydns: test with TOASTER_HOSTNAME if example.com not in data file #308
- dovecot: if sieve not in local.conf, do not try compiling sieve #308
- haraka: skip LMTP attempts, until Haraka outbound is fixed #308
- geoip,haraka: install using npm-node8 #308
- geoip: restrict to npm 4 since 5 is unstable #307
- rspamd: only enable phishing when RAM > 4GB #305

## 2017-11

- mysql ipv6 grants #299
- generate TLS certs needed for sha256 password #297
- dns: extend SPF policy to local nets #296
- enable config for PUBLIC_IP4 and PUBLIC_IP6 #295
- show URL for FreeBSD package when downloading #295
- base: create dhparam.pem if missing (for upgrades) #295
- vpopmail: do not leave .bak file in periodic dir #295
- qmail: add comment when updating control/me #294
- dns: configure private DNS for TOASTER_HOSTNAME #294
- haraka: if config/me does not exist, write TOASTER_HOSTNAME to it #294
- dns: add SPF records #294

## 2017-10

- Curl not installed and curl logging reduction #293
- configure nginx proxy for ipv6 #291
- net mgmt: make use of NRPE/munin config settings #289
- syslogd: allow from ${JAIL_IP6}/64 #286
- monitor: preserve munin data files, munin.conf #281
- monitor: use CGI method for lighttpd (reduce load) #281
- dovecot: compile dovecot pigeonhole so they are not out of sync #281

## 2017-09

- nginx: add lets encrypt rule #273
- dovecot: add trash plugin to protocol imap #273
- haraka: install from git #268
- letsencrypt: install socat, the next version of acme.sh requires it #267
- haraka: skip installing dev deps #267
- install sshguard w/pf config #266


## 2017-08

- improve elasticsearch 5 install reliability
- IPv6 support #257
    - assign random IPv6 network when installing
    - add IPv6 address to all jails when created
    - add forward and reverse DNS for IPv6 addrs to local DNS
    - update /etc/pf.conf when no IPv6 rules
    - update jails to listen on IPv6: clamav, dovecot, nginx, haproxy, haraka, lighttpd (webmail, qmailadmin, sqwebmail
- add TOASTER_ORG_NAME setting
- add DCC jail (#259)
    - can be run by spamassassin, rspamd, and Haraka
    - add config for rspamd and update config for spamassassin
- add_pf_portmap: dynamically add PF rules when jails installed
- dovecot:
    - enable LMTP service
    - add sieve learning scripts for rspamd & spamassassin
- rspamd:
    - add config for dcc
    - enable phishing
    - set a randomly generated rspamd password
- mailfilter: save to Junk (was Spam), adopt RFC behavior
- mail-toaster.sh: use addr family to narrow ifconfig output
- beef up TLS security in dovecot & haproxy #245
- add knot dns build #247
- add gitlab worker and master #246, #248
- update elasticsearch from v2 -> v5 #243


## 2017-06

- add jails to startup list when created #241
- add mongodb #232
- configure lighttpd to log real IP (trust haproxy) #230
- add unifi jail #227


## 2017-02

- add grafana jail #211
- enable innodb file per table #208
- provision Horde Groupware #203
- after successful LE cert install, update haproxy ssl crt dir #199
- update rspamd to use of our Redis server #192


## 2017-01

- add provision-squirrelcart #184
- add Ntimed support #183
- add provision-whmcs #182
- vpopmail: consolidate build into include/vpopmail #181
- add provision-smf #170
- reduce redundant PHP & nginx code with include #168
- add provision-mediawiki #167


## 2016-12

- use geoiplookup to set SSL cert default location #164
- zsh shell and vimrc #158
- base: add decent configs for csh shells #157
- add rainloop webmail #144
- add letsencrypt support #135
- add tinydns support #142


## 2016-11

- now every jail has a data FS #134
- haraka: enable haraka.log rotation #126
- add dhcp support #110
- install and enable toaster-quota-report #103
- mysql: disable innodb double writes (redundant on ZFS) #101
- update clamav unofficial to 5.4.1 #100
- install haraka plugins on data fs #95
- spamassassin: add data fs #92


## 2016-10

- dovecot: add /data dir
- nictool: add provision script
- sqwebmail: add provision script
- enable haraka-plugin-log-reader
- avg: preserve signatures across deployments #89


## 2016-09

- make config persistent in mail-toaster.conf
- haraka: persistent data dir
- provision-memcached
- provision-sphinxsearch
- mysql: add option for MariaDB
- provision-php7
- provision-elasticsearch


## 2016-02

- haproxy: add data dir


## 2016-01

- add provision-nginx, minecraft, joomla
- mysql: preserve my.cnf across provisions
- base: update it


## 2015-12-29

- ssmtp: forward cron/root emails to vpopmail jail
- dovecot: raise TLS encryption requirements
- haproxy: remove RC4 ciphers from cipher list
- vpopmail: configure qmail local aliases
- base
    - install periodic.conf
    - disable adjkerntz & atrun
    - disable passwordless root account
- haraka: add limit plugin


## 2015-12-21

- add clamav data fs (so downloaded dbs persist)
- provisioning jails share pkg cache with host
- calc 4th IP octet based on start
- optionally install nrpe agent


## 2015-12-13

- provision scripts for redis & geoip


## 2015-12-07

- switch to lo1 for jail networking (was lo0)
- switch from 127.* IPs to 172.16.* IPs.


## 2015-12-05

- provision script for host
- data fs for webmail


## 2015-12-02

- provision scripts for vpopmail, dovecot, and persistent data filesystems


## 2015-11-29

- provision scripts for haproxy, webmail, squirrelmail, roundcube, haraka
- provision scripts for spamassassin, avg


## 2015-11-28 - GitHub Project

- consolidating the instructions into functions
- mail-toaster.sh, config loading & shared functions
- provision scripts for base, dns, mysql, clamav, rspamd jails


## 2014-02-16 - Birth

Born as a set of instructions on the TNPI wiki
