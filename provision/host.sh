#!/bin/sh

set -e

. mail-toaster.sh

export JAIL_START_EXTRA=""
export JAIL_CONF_EXTRA=""
export JAIL_FSTAB=""

mt6-include shell
mt6-include mta

configure_ntp()
{
	if [ "$TOASTER_NTP" = "ntimed" ]; then
		configure_ntimed
	elif [ "$TOASTER_NTP" = "openntpd" ]; then
		configure_openntpd
	elif [ "$TOASTER_NTP" = "chrony" ]; then
		configure_chrony
	else
		tell_status "TOASTER_NTP unset, defaulting to ntpd"
		configure_ntpd
	fi
}

configure_ntimed()
{
	disable_ntpd

	tell_status "installing and enabling Ntimed"
	pkg install -y ntimed
	sysrc ntimed_enable=YES
	service ntimed start
}

configure_ntpd()
{
	if [ -e /etc/rc.d/ntpd ]; then
		tell_status "NTPd is part of base system"
	else
		tell_status "installing NTPd from ports"
		pkg install -y ntp
	fi

	if ! grep -q ^ntpd_enable /etc/rc.conf; then
		tell_status "enabling NTPd"
		sysrc ntpd_enable=YES
		sysrc ntpd_sync_on_start=YES
		service ntpd restart
	fi
}

configure_openntpd()
{
	disable_ntpd

	pkg install -y openntpd
	sysrc openntpd_enable=YES
	service openntpd restart
}

configure_chrony()
{
	disable_ntpd

	pkg install -y chrony-lite
	sysrc chronyd_enable=YES
	if pgrep -q chronyd; then
		service chronyd restart
	else
		service chronyd start
	fi
}

disable_ntpd()
{
	if grep -qs ^ntpd_enable /etc/rc.conf; then
		tell_status "disabling NTPd"
		service ntpd onestop || echo -n
		sysrc ntpd_enable=NO
	fi

	if grep -q ^ntpd_sync_on_start /etc/rc.conf; then
		sysrc ntpd_sync_on_start="NO"
	fi
}

# sysrc -n reports a /etc/defaults/rc.conf value as if the admin had set it,
# and -f does not suppress that fallback, so read the file itself
rc_conf_get()
{
	local _file="${2:-/etc/rc.conf}"
	[ -f "$_file" ] || return 0

	# a later assignment wins, as it would when rc.conf is sourced. sed finds
	# no match without failing, which grep in a pipeline would.
	sed -n "s/^$1=//p" "$_file" | tail -1 | sed -e 's/^"//' -e 's/"$//'
}

# values update_syslogd has generated over time, safe to replace on upgrade
syslogd_flags_are_ours()
{
	local _v4="-b $JAIL_NET_PREFIX.1 -a $JAIL_NET_PREFIX.0$JAIL_NET_MASK:*"

	case "$1" in
		"$_v4 -cc") ;;
		"$_v4 -a [$JAIL_NET6]/64:* -cc") ;;
		"$_v4 -a [$JAIL_NET6]/112:* -cc") ;;
		"$_v4 -a [$JAIL_NET6:0]/112:* -cc") ;;
		"$_v4 -b [$JAIL_NET6:1] -a [$JAIL_NET6:0]/112:* -cc") ;;
		"-b $JAIL_NET_PREFIX.1 -b [$JAIL_NET6:1] -a $JAIL_NET_PREFIX.0$JAIL_NET_MASK:* -a [$JAIL_NET6:0]/112:* -cc") ;;
		*) return 1 ;;
	esac
}

update_syslogd()
{
	local _ip6=""
	if jail_has_ip6; then
		_ip6=" -b [$JAIL_NET6:1] -a [$JAIL_NET6:0]/112:*"
	fi

	local _sysflags="-b $JAIL_NET_PREFIX.1 -a $JAIL_NET_PREFIX.0$JAIL_NET_MASK:*$_ip6 -cc"

	local _current; _current=$(rc_conf_get syslogd_flags)

	if [ "$_current" = "$_sysflags" ]; then return; fi

	if [ -n "$_current" ] && ! syslogd_flags_are_ours "$_current"; then
		tell_status "preserving syslogd_flags"
		echo "CAUTION: double check syslogd_flags in /etc/rc.conf"
		echo "existing:"
		echo "syslogd_flags=$_current"
		echo "desired:"
		echo "syslogd_flags=$_sysflags"
		return
	fi

	tell_status "configuring syslog to accept messages from jails"
	sysrc syslogd_flags="$_sysflags"
	service syslogd restart
}

install_periodic_conf()
{
	store_config /etc/periodic.conf <<EO_PERIODIC
# older versions of FreeBSD bark b/c these are defined in
# /etc/defaults/periodic.conf and do not exist. Hush.
daily_local=""
weekly_local=""
monthly_local=""

# in case /etc/aliases isn't set up properly
daily_output="$TOASTER_ADMIN_EMAIL"
weekly_output="$TOASTER_ADMIN_EMAIL"
monthly_output="$TOASTER_ADMIN_EMAIL"

security_show_success="NO"
security_show_info="YES"
security_status_baseaudit_enable="NO"
security_status_chksetuid_enable="NO"
security_status_neggrpperm_enable="NO"
security_status_pkgaudit_enable="YES"
security_status_pkgaudit_quiet="YES"
security_status_pkgaudit_jails="dns"
security_status_tcpwrap_enable="YES"

security_status_ipfwlimit_enable="NO"
security_status_ipfwdenied_enable="NO"
security_status_pfdenied_enable="NO"

daily_accounting_enable="NO"
daily_accounting_compress="YES"
daily_clean_disks_enable="NO"
daily_clean_disks_days=14
daily_clean_disks_verbose="NO"
daily_clean_hoststat_enable="NO"
daily_clean_tmps_enable="YES"
daily_clean_tmps_verbose="NO"
daily_news_expire_enable="NO"
daily_scrub_zfs_enable="YES"

daily_show_success="NO"
daily_show_info="NO"
daily_show_badconfig="YES"

daily_status_disks_enable="NO"
daily_status_include_submit_mailq="NO"
daily_status_mail_rejects_enable="YES"
daily_status_mailq_enable="NO"
daily_status_rwho_enable="NO"
daily_submit_queuerun="NO"
daily_status_smart_enable=YES
daily_status_smart_devices="AUTO"

weekly_show_success="NO"
weekly_show_info="NO"
weekly_show_badconfig="YES"
weekly_whatis_enable="NO"

monthly_show_success="NO"
monthly_show_info="NO"
monthly_show_badconfig="YES"
EO_PERIODIC
}

constrain_sshd_to_host()
{
	if grep -q ListenAddress /etc/rc.conf; then
		tell_status "preserving sshd_flags ListenAddress"
		return
	fi

	tell_status "checking sshd listening scope"
	if ! sockstat -L | grep -E '\*:22 '; then
		return
	fi

	get_public_ip4
	get_public_ip6

	local IP_MSG="	Your public IP(s) are detected as"
	if [ -n "$PUBLIC_IP4" ]; then IP_MSG="$IP_MSG $PUBLIC_IP4"; fi
	if [ -n "$PUBLIC_IP6" ]; then
		IP_MSG="$IP_MSG
		and $PUBLIC_IP6"
	fi

	if [ -t 0 ]; then
		local _confirm_msg="
	To not interfere with the jails, sshd should be constrained to
	listening on your hosts public facing IP(s).

	$IP_MSG

	May I update your sshd config?
	"
		bsddialog --yesno "$_confirm_msg" 13 70 || return
	fi

	tell_status "Limiting SSHd to host IP address"

	if [ -n "$PUBLIC_IP4" ]; then
		sysrc sshd_flags+=" \-o ListenAddress=$PUBLIC_IP4"
	fi
	if [ -n "$PUBLIC_IP6" ]; then
		sysrc sshd_flags+=" \-o ListenAddress=$PUBLIC_IP6"
	fi

	service sshd configtest
	service sshd restart
}

sshd_reorder()
{
	_file="/usr/local/etc/rc.d/sshd_reorder"
	if [ -x "$_file" ]; then
		tell_status "preserving sshd_reorder"
		return
	fi

	tell_status "starting sshd earlier"
	if [ ! -d "/usr/local/etc/rc.d" ]; then mkdir -p "/usr/local/etc/rc.d"; fi
	tee "$_file" <<EO_SSHD_REORDER
#!/bin/sh
# start up sshd earlier, particularly before jails
# see https://bugs.freebsd.org/bugzilla/show_bug.cgi?id=190447

# PROVIDE: sshd_reorder
# REQUIRE: LOGIN sshd
# BEFORE: jail

EO_SSHD_REORDER
	chmod 755 "$_file"
}

lookup_geo_defaults()
{
	_cc=$(fetch -q -o - https://ipinfo.io/country || echo)
	_state=$(fetch -q -o - https://ipinfo.io/region || echo)
	_city=$(fetch -q -o - https://ipinfo.io/city || echo)

	if [ -z "$_cc$_state$_city" ]; then
		tell_status "no answer from ipinfo.io, locality unset"
	fi
}

update_openssl_defaults()
{
	if grep -q commonName_default /etc/ssl/openssl.cnf; then
		return
	fi

	tell_status "updating openssl.cnf defaults"
	lookup_geo_defaults
	sed_inplace \
		-e '/^commonName_max.*/ a\
commonName_default = '"$TOASTER_HOSTNAME" \
		-e '/^emailAddress_max.*/ a\
emailAddress_default = '"$TOASTER_ADMIN_EMAIL" \
		-e '/^localityName.*/ a\
localityName_default = '"$_city" \
		-e "/^countryName_default/ s/AU/$_cc/" \
		-e "/^stateOrProvinceName_default/ s/Some-State/$_state/" \
		-e "/^0.organizationName_default/ s/Internet Widgits Pty Ltd/$TOASTER_ORG_NAME/" \
		/etc/ssl/openssl.cnf
}

configure_tls_certs()
{
	local KEYFILE=/etc/ssl/private/server.key
	local CRTFILE=/etc/ssl/certs/server.crt

	if [ -s "$KEYFILE" ] && [ -s "$CRTFILE" ]; then
		tell_status "TLS certificate exists"
		return
	fi

	if [ ! -d /etc/ssl/certs ]; then
		mkdir "/etc/ssl/certs"
	fi

	if [ ! -d /etc/ssl/private ]; then
		mkdir "/etc/ssl/private"
		chmod o-r "/etc/ssl/private"
	fi

	update_openssl_defaults

	if [ -s "$KEYFILE" ] && [ -s "$CRTFILE" ]; then
		tell_status "preserving existing TLS certificate"
		return
	fi

	echo
	echo "A number of daemons use TLS to encrypt connections. Setting up TLS now"
	echo "  saves having to do it multiple times later."
	tell_status "Generating self-signed SSL certificates"

	if [ -t 0 ]; then
		# prompt user for values
		openssl req -x509 -nodes -days 2190 -newkey rsa:2048 \
			-keyout "$KEYFILE" -out "$CRTFILE"
	else
		lookup_geo_defaults

		local SUBJ=""
		[ -z "$_cc" ]    || SUBJ="$SUBJ/C=$_cc"
		[ -z "$_state" ] || SUBJ="$SUBJ/ST=$_state"
		[ -z "$_city" ]  || SUBJ="$SUBJ/L=$_city"
		SUBJ="$SUBJ/O=Mail Toaster/CN=$TOASTER_HOSTNAME"

		echo "subject: $SUBJ"
		openssl req -x509 -nodes -days 2190 -newkey rsa:2048 \
			-keyout "$KEYFILE" -out "$CRTFILE" -subj "$SUBJ"
	fi

	if [ ! -f /etc/ssl/private/server.key ]; then
		fatal_err "no TLS key was generated!"
	fi
}

configure_dhparams()
{
	local DHP="/etc/ssl/dhparam.pem"
	if [ ! -f "$DHP" ]; then
		tell_status "Generating a 2048 bit dhparams file"
		openssl dhparam -out "$DHP" 2048
	fi
}

sshguard_drop_maillog()
{
	local _conf="${1:-/usr/local/etc/sshguard.conf}"

	if ! grep -qsxF 'FILES="/var/log/auth.log /var/log/maillog"' "$_conf"; then
		return 1
	fi

	tell_status "limiting sshguard to auth.log"
	sed_inplace -e '/^FILES=/ s| /var/log/maillog||' "$_conf"
}

install_sshguard()
{
	if pkg info -e sshguard; then
		tell_status "sshguard installed"
		if sshguard_drop_maillog; then
			if service sshguard status > /dev/null 2>&1; then
				service sshguard restart
			fi
		fi
		return
	fi

	tell_status "installing sshguard"
	pkg install -y sshguard

	tell_status "configuring sshguard for PF"
	sed_inplace \
		-e '/sshg-fw-null/ s/^B/#B/' \
		-e '/sshg-fw-pf/ s/^#//' \
		/usr/local/etc/sshguard.conf
	if ! sshguard_drop_maillog; then
		tell_status "preserving FILES in sshguard.conf"
	fi

	tell_status "starting sshguard"
	sysrc sshguard_enable=YES
	service sshguard start
}

check_global_listeners()
{
	tell_status "checking for host listeners on all IPs"

	if sockstat -L -4 -6 | grep -E '\*:[0-9]' | grep -v 123; then
		echo "oops!, you should not having anything listening on all your IP addresses!"
		if [ -t 0 ]; then exit 2; fi

		echo "Not interactive, continuing anyway."
	fi
}

pf_bruteforce_expire()
{
	store_exec /usr/local/etc/periodic/security/pf_bruteforce_expire <<EO_PF_EXPIRE
#!/bin/sh
# expire after 7 days
/sbin/pfctl -t bruteforce -T expire 604800
EO_PF_EXPIRE
}

configure_ipv6()
{
	get_public_ip6

	if [ -n "$PUBLIC_IP6" ] && [ -n "$PUBLIC_NIC" ]; then
		sysrc ipv6_activate_all_interfaces="YES"
		sysrc ipv6_cpe_wanif="$PUBLIC_NIC"
		sysrc ipv6_gateway_enable="YES"
		sysctl net.inet6.ip6.forwarding=1

		# disable DAD so jailed daemons have IPv6 addrs ready when they start
		sysctl net.inet6.ip6.dad_count=0
		grep -q ^net.inet6.ip6.dad_count /etc/sysctl.conf || \
		    echo "net.inet6.ip6.dad_count=0" >> /etc/sysctl.conf
	fi
}

add_jail_nat()
{
	configure_pf_conf

	kldstat -q -m pf || kldload pf

	grep -q ^pf_enable /etc/rc.conf || sysrc pf_enable=YES
	if ! /sbin/pfctl -s Running; then
		/etc/rc.d/pf start
	else
		/sbin/pfctl -f /etc/pf.conf
	fi

	pf_bruteforce_expire
}

# jails NAT to PUBLIC_IP6, so an address the NIC lacks gets no replies
warn_if_public_ip6_unassigned()
{
	if ifconfig "$1" inet6 2>/dev/null | awk -v ip="$PUBLIC_IP6" '$1 == "inet6" && $2 == ip { found = 1 } END { exit !found }'; then
		return
	fi

	echo
	echo "WARNING: PUBLIC_IP6 $PUBLIC_IP6 is not assigned to $1, jail IPv6 traffic will time out."
	echo "  Add it to $1 or set PUBLIC_IP6 in mail-toaster.conf to an address $1 has."
	echo
	sleep 5
}

configure_pf_conf()
{
	if [ -z "$PUBLIC_NIC" ]; then fatal_err "PUBLIC_NIC unset!"; fi

	local _members="" _nic4="" _nic6=""

	if has_public_ip4; then _members="\$ext_ip4"; _nic4="$PUBLIC_NIC"; fi
	if has_public_ip6; then
		_members="${_members:+$_members, }\$ext_ip6"
		_nic6="$PUBLIC_NIC"
		warn_if_public_ip6_unassigned "$_nic6"
	fi

	if [ -z "$_members" ]; then
		fatal_err "no public IPv4 or IPv6 found on $PUBLIC_NIC!"
	fi

	if [ -z "$_nic4" ]; then _nic4="$_nic6"; fi
	if [ -z "$_nic6" ]; then _nic6="$_nic4"; fi

	local _ifs="$_nic4"
	if [ "$_nic6" != "$_nic4" ]; then _ifs="$_ifs $_nic6"; fi

	tell_status "setting up the PF firewall and NAT for jails"
	store_config "/etc/pf.conf" "update" <<EO_PF_RULES
## Macros

ext_if="$_nic4"
ext_if6="$_nic6"
ext_ifs="{ $_ifs }"
ext_ip4="$PUBLIC_IP4"
ext_ip6="$PUBLIC_IP6"

jail_ip4="$JAIL_NET_PREFIX.0${JAIL_NET_MASK}"
jail_ip6="$JAIL_NET6:0/112"

table <ext_ip>  { $_members } persist
table <ext_ip4> { \$ext_ip4 } persist
table <ext_ip6> { \$ext_ip6 } persist

table <bruteforce> persist
table <sshguard> persist
table <ssh_exempt> { \$jail_ip4, \$jail_ip6, 127.0.0.0/8, ::1 } persist

## NAT / Network Address Translation

binat-anchor "binat/*"

nat-anchor "nat/*"

# default route to the internet for jails
nat on \$ext_if  inet  from \$jail_ip4 to any -> (\$ext_if)
nat on \$ext_if6 inet6 from \$jail_ip6 to any -> <ext_ip6>

## Redirection

rdr-anchor "rdr/*"

## Filtering

# allow anchor is deprecated, use filter instead
anchor "allow/*"
anchor "filter/*"

# block everything by default. Be careful!
#block in log on \$ext_if

block in quick from <bruteforce>

block in quick proto tcp from <sshguard> to any port ssh

# DHCP
pass in inet  proto udp from port 67 to port 68
pass in inet6 proto udp from port 547 to port 546

# IPv6 routing
pass in inet6 proto ipv6-icmp icmp6-type { 134, 135, 136 }

# NTP
pass out quick on \$ext_ifs proto udp to any port ntp keep state

pass in quick proto tcp from ! <ssh_exempt> to port ssh \
        flags S/SA synproxy state \
        (max-src-conn 10, max-src-conn-rate 8/15, overload <bruteforce> flush global)

EO_PF_RULES
}

install_jailmanage()
{
	if [ -s /usr/local/bin/jailmanage ]; then return; fi

	tell_status "installing jailmanage"
	if [ ! -d "/usr/local/bin" ]; then mkdir -p "/usr/local/bin"; fi
	fetch -o /usr/local/bin/jailmanage https://raw.githubusercontent.com/msimerson/jailmanage/master/jailmanage.sh
	chmod 755 /usr/local/bin/jailmanage
}

enable_jails_start()
{
	tell_status "enabling jails"
	sysrc jail_enable=YES

	if ! grep -q jail_reverse_stop /etc/rc.conf; then
		tell_status "reverse jails when shutting down"
		sysrc jail_reverse_stop=YES
	fi

	if grep -q ^jail_list /etc/rc.conf; then
		tell_status "preserving jail order"
	fi

	if [ -d /etc/jail.conf.d ]; then
		add_jail_conf stage
	else
		grep -sq 'exec' /etc/jail.conf || jail_conf_header
	fi
}

is_installed() {
	command -v "$1" >/dev/null 2>&1
}

update_ports_tree()
{
	if [ ! -t 0 ]; then
		echo "Not interactive, it's on you to update the ports tree!"
		return
	fi

	if [ -d "/usr/ports/.git" ]; then
		if is_installed gitup; then
			tell_status "updating FreeBSD ports tree (gitup)"
			gitup ports
		elif is_installed git; then
			tell_status "updating FreeBSD ports tree (git)"
			cd "/usr/ports/" || return
			git pull
			cd - || return
		fi
	else
		if is_installed portsnap; then
			tell_status "updating FreeBSD ports tree (portsnap)"
			portsnap fetch

			if [ -d /usr/ports/mail/vpopmail ]; then
				portsnap update || portsnap extract
			else
				portsnap extract
			fi
		fi
	fi
}

update_freebsd()
{
	if [ ! -t 0 ]; then
		echo "Not interactive, it's on you to keep FreeBSD updated!"
		return
	fi

	if grep -q '^Components src' /etc/freebsd-update.conf; then
		tell_status "remove src from freebsd-update"
		sed_inplace -e '/^Components/ s/src //' /etc/freebsd-update.conf
	fi

	if pkg info -e FreeBSD-bootloader; then
		echo "FreBSD pkgbase detected"
	else
		tell_status "updating FreeBSD with security patches"
		freebsd-update fetch install

		tell_status "clearing freebsd-update cache"
		rm -rf /var/db/freebsd-update/*
	fi

	tell_status "updating FreeBSD pkg collection"
	pkg update

	if ! pkg info -e ca_root_nss; then
		tell_status "install CA root certs, so https URLs work"
		pkg install -y ca_root_nss
	fi

	tell_status "upgrading installed FreeBSD packages"
	pkg upgrade -y

	update_ports_tree
}

plumb_jail_nic()
{
	if [ "$JAIL_NET_INTERFACE" != "lo1" ]; then
		tell_status "plumb_jail_nic: using $JAIL_NET_INTERFACE"
		return;
	fi

	if ! grep -q cloned_interfaces /etc/rc.conf; then
		tell_status "plumb lo1 interface at startup"
		sysrc cloned_interfaces+=lo1
	fi

	if ifconfig lo1 2>&1 | grep -q 'does not exist'; then
		tell_status "plumb lo1 interface"
		ifconfig lo1 create description MT6-jails
	fi
}

assign_syslog_ip()
{
	if ! sysrc -cq ifconfig_lo1; then
		tell_status "adding syslog IPv4 to lo1"
		sysrc ifconfig_lo1="$JAIL_NET_PREFIX.1 netmask 255.255.255.0"
	fi

	if ! sysrc -cq ifconfig_lo1_ipv6; then
		tell_status "adding syslog IPv6 to lo1"
		sysrc ifconfig_lo1_ipv6="$JAIL_NET6:1/112"
	fi

	if ! ifconfig lo1 2>&1 | grep -q "$JAIL_NET_PREFIX.1 "; then
		echo "assigning $JAIL_NET_PREFIX.1 to lo1"
		ifconfig lo1 "$JAIL_NET_PREFIX.1" netmask 255.255.255.0
	fi

	if ! ifconfig lo1 2>&1 | grep -q "$JAIL_NET6:1 "; then
		echo "assigning $JAIL_NET6:1 to lo1"
		ifconfig lo1 inet6 "$JAIL_NET6:1/112"
	fi
}

configure_etc_hosts()
{
	# this is really important since syslog does a DNS lookup for the remote
	# hosts DNS on *every* incoming syslog message.
	if grep -q "^$JAIL_NET_PREFIX" /etc/hosts; then
		tell_status "removing /etc/hosts toaster additions"
		sed_inplace -e "/^$JAIL_NET_PREFIX.*/d" /etc/hosts
	fi

	tell_status "adding /etc/hosts entries"
	local _hosts

	for _j in $JAIL_ORDERED_LIST; do
		_hosts="$_hosts
$(get_jail_ip4 "$_j")		$_j"
	done

	echo "$_hosts" >> "/etc/hosts"
}

update_mt6()
{
	if [ -d ".git" ]; then
		git remote update
		git status -u no
	fi
}

update_host() {
	sysrc -c -q background_fsck=NO || sysrc -q background_fsck=NO
	update_mt6
	update_freebsd
	configure_pkg_latest ""
	configure_pkg_extra ""
	configure_ntp
	configure_mta
	install_periodic_conf
	constrain_sshd_to_host
	sshd_reorder
	plumb_jail_nic
	assign_syslog_ip
	update_syslogd
	configure_ipv6
	add_jail_nat
	configure_tls_certs
	configure_dhparams
	install_sshguard
	enable_jails_start
	install_jailmanage
	configure_etc_hosts
	configure_csh_shell ""
	configure_bourne_shell ""
	test -e "/etc/localtime" || tzsetup
	check_global_listeners
	echo; echo "Success! Your host is ready to install Mail Toaster 6!"; echo
}

update_host
