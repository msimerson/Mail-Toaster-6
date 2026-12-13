#!/bin/sh

export MT6_TEST_ENV=${MT6_TEST_ENV:-0}
export CI=${CI:-0}

tell_status()
{
	echo; echo "   ***   $1   ***"; echo
	if [ -t 0 ] && [ "$MT6_TEST_ENV" != "1" ]; then sleep 1; fi
}

mt6_config_hint()
{
	if [ -n "$1" ]; then echo; echo "ERROR: invalid $1"; echo; fi
	echo; echo "Next step, edit ${MT6_CONF:-conf.d/mail-toaster.conf}!"; echo
	echo "See: https://github.com/msimerson/Mail-Toaster-6/wiki/FreeBSD"; echo
}

mt6-update()
{
	fetch "$TOASTER_SRC_URL/mail-toaster.sh"
	# shellcheck disable=SC1091
	. mail-toaster.sh
}

check_last_hour() {
	timestamp_file="${TMPDIR:-/tmp}/.mt6_fetch"
	current=$(date +%s)
	last=$(cat "$timestamp_file" 2>/dev/null || echo 0)

	if [ $((current - last)) -ge 3600 ]; then
		echo "$current" > "$timestamp_file"
		return 1  # Not within last hour (or first run)
	else
		return 0  # Within last hour
	fi
}

mt6-fetch()
{
	local _dir="$1"
	local _file="$2"

	if [ -z "$_dir" ] || [ -z "$_file" ]; then
		echo "FATAL: invalid args to mt6-fetch"; return 1
	fi

	if [ -d ".git" ]; then
		if [ "$CI" = "true" ]; then return; fi
		if ! check_last_hour; then
			tell_status "git repo, check status, skip fetch"
			git remote update && git status
		fi
		return
	fi

	if [ ! -d "$_dir" ]; then mkdir "$_dir"; fi

	fetch -o "$_dir" -m "$TOASTER_SRC_URL/$_dir/$2"
}

mt6-include()
{
	mt6-fetch include "$1.sh"

	if [ ! -f "include/$1.sh" ]; then
		echo "unable to download include/$1.sh"
		exit
	fi

	# shellcheck source=include/$.sh disable=SC1091
	. "include/$1.sh"
}

mt6_init()
{
	for _i in util config zfs jail network tls; do
		mt6-include "$_i"
	done

	# load the local config file
	config
	mt6_defaults
	mt6_version_check

	# Required settings
	export TOASTER_HOSTNAME=${TOASTER_HOSTNAME:="mail.example.com"} || exit 1
	export TOASTER_MAIL_DOMAIN=${TOASTER_MAIL_DOMAIN:="example.com"}
	export TOASTER_ADMIN_EMAIL=${TOASTER_ADMIN_EMAIL:="postmaster@$TOASTER_MAIL_DOMAIN"}

	# shellcheck disable=2009,2317
	if ps -o args= -p "$$" | grep csh; then
		echo; echo "ERROR: switch to sh or bash"; return 1; exit 1;
	fi
	echo "shell: $SHELL"

	if [ "$TOASTER_MYSQL" = "1" ]; then
		echo "mysql enabled"
	fi

	# shellcheck disable=2317
	if [ "$TOASTER_HOSTNAME" = "mail.example.com" ]; then
		mt6_config_hint TOASTER_HOSTNAME; return 1; exit 1
	fi
	echo "toaster host: $TOASTER_HOSTNAME"

	# shellcheck disable=2317
	if [ "$TOASTER_MAIL_DOMAIN" = "example.com" ]; then
		mt6_config_hint TOASTER_MAIL_DOMAIN; return 1; exit 1
	fi
	echo "email domain: $TOASTER_MAIL_DOMAIN"

	if [ -z "$JAIL_NET6" ]; then
		JAIL_NET6=$(get_random_ip6net)
		echo "export JAIL_NET6=\"$JAIL_NET6\"" >> "$MT6_CONF"
		export JAIL_NET6
	fi

	# little below here should need customizing. If so, consider opening
	# an issue or PR at https://github.com/msimerson/Mail-Toaster-6
	export ZFS_JAIL_VOL="${ZFS_VOL}${ZFS_JAIL_MNT}"
	export ZFS_DATA_VOL="${ZFS_VOL}${ZFS_DATA_MNT}"

	export FBSD_REL_VER FBSD_PATCH_VER
	if [ "$(uname)" = 'FreeBSD' ]; then
		FBSD_REL_VER=$(/bin/freebsd-version | /usr/bin/cut -f1-2 -d'-')
		FBSD_PATCH_VER=$(/bin/freebsd-version | /usr/bin/cut -f3 -d'-')
		FBSD_PATCH_VER=${FBSD_PATCH_VER:="p0"}
	fi

	# the 'base' jail that other jails are cloned from. This will be named as the
	# host OS version, eg: base-13.2-RELEASE and the snapshot name will be the OS
	# patch level, eg: base-13.2-RELEASE@p3
	export BASE_NAME="base-$FBSD_REL_VER"
	export BASE_VOL="$ZFS_JAIL_VOL/$BASE_NAME"
	export BASE_SNAP="${BASE_VOL}@${FBSD_PATCH_VER}"
	export BASE_MNT="$ZFS_JAIL_MNT/$BASE_NAME"

	export STAGE_MNT="$ZFS_JAIL_MNT/stage"

	export SAFE_NAME; SAFE_NAME=$(safe_jailname stage)
	if [ -z "$SAFE_NAME" ]; then echo "unset SAFE_NAME"; exit; fi
}

export TOASTER_SRC_URL=${TOASTER_SRC_URL:="https://raw.githubusercontent.com/msimerson/Mail-Toaster-6/master"}

if [ "${MT6_TEST_ENV:-0}" != "1" ]; then
	mt6_init
fi

fatal_err() { echo; echo "FATAL: $1"; echo; exit 1; }

sed_inplace() {
    # Usage: sed_inplace 's/old/new/g' filename.txt

    case "$(uname)" in
        Linux*)  sed -i "$@" ;;
        FreeBSD*|Darwin*) sed -i '' "$@" ;;
        *)
            # Fallback for POSIX-strict environments without -i support
            echo "Unknown OS, using temp file fallback" >&2
            pattern="$1"
            file="$2"
            tmp_file=$(mktemp)
            sed "$pattern" "$file" > "$tmp_file" && mv "$tmp_file" "$file"
            ;;
    esac
}

stage_unmount()
{
	# an empty STAGE_MNT would match every mountpoint on the host
	[ -n "$STAGE_MNT" ] || fatal_err "stage_unmount: STAGE_MNT is unset"

	for _fs in $(mount | awk -v p="$STAGE_MNT/" 'index($3, p) == 1 { print $3 }' | sort -ru); do
		echo "umount $_fs"
		umount "$_fs"
	done
}

cleanup_staged_fs()
{
	tell_status "stage cleanup"
	stop_jail stage
	stage_unmount
	zfs_destroy_fs "$ZFS_JAIL_VOL/stage" -f
}

install_fstab()
{
	_data_mount="$(get_jail_data "$1")"
	_jail_mount="$ZFS_JAIL_MNT/$1"
	_host_etc="$(get_jail_host_etc "$1")"
	_fstab="$_host_etc/fstab"

	if [ ! -d "$_host_etc" ]; then
		install -d -m 0755 "$_host_etc" || exit 1
	fi

	tell_status "writing data mount to $_fstab"
	local _nosuid=",nosuid"
	[ "$1" != vpopmail ] || _nosuid=""
	echo "# Device                Mountpoint      FStype  Options         Dump    Pass#" | tee "$_fstab" || exit 1
	echo "$_data_mount       $_jail_mount/data nullfs  rw$_nosuid   0  0" | tee -a "$_fstab"

	if [ -n "$JAIL_FSTAB" ]; then
		tell_status "appending JAIL_FSTAB to fstab"
		echo "$JAIL_FSTAB" | tee -a "$_fstab" || exit 1
	fi

	if [ "$TOASTER_USE_TMPFS" = 1 ]; then
		if ! grep -q "$_jail_mount/tmp" "$_fstab"; then
			tell_status "adding tmpfs to fstab"
			echo "tmpfs $_jail_mount/tmp     tmpfs rw,mode=01777,noexec,nosuid  0  0" | tee -a "$_fstab"
			echo "tmpfs $_jail_mount/var/run tmpfs rw,mode=01755,noexec,nosuid  0  0" | tee -a "$_fstab"
		fi
	fi

	# ports build under /tmp/portbuild (WRKDIRPREFIX, set in provision/base.sh),
	# which noexec breaks. Only the stage builds ports; the promoted jail keeps noexec.
	sed -e "s|^$ZFS_JAIL_MNT/$1|$STAGE_MNT|" \
		-e "s|[[:space:]]$ZFS_JAIL_MNT/$1| $STAGE_MNT|" \
		-e "\|[[:space:]]$STAGE_MNT/tmp[[:space:]]| s|,noexec||" \
		"$_fstab" > \
		"$_fstab.stage" || exit 1

	tell_status "appending pkg & ports to fstab.stage"
	echo "/usr/ports         $STAGE_MNT/usr/ports       nullfs rw  0  0" | tee -a "$_fstab.stage"
	echo "/var/cache/pkg     $STAGE_MNT/var/cache/pkg   nullfs rw  0  0" | tee -a "$_fstab.stage"

	# copy staged fstab into place for jail shutdown
	if [ ! -d "$(get_jail_host_etc stage)" ]; then
		mkdir -p "$(get_jail_host_etc stage)" || exit 1
	fi
	cp "$_fstab.stage" "$(get_jail_host_etc stage)/fstab" || exit 1
}

fstab_add_mount() {
	if [ -z "$3" ]; then
		echo "Error: invalid args to fstab_add_mount" >&2
		exit 1
	fi

	local jail_name="$1"
	local fs_path="$2"
	local mount_point="$3"
	local fs_type="${4:-nullfs}"
	local opts="${5:-rw}"
	local fstab
	fstab="$(get_jail_host_etc "$jail_name")/fstab"

	for _file in "$fstab" "${fstab}.stage"; do
		if ! grep -qs "^$fs_path" "$_file"; then
			tell_status "adding $fs_path volume to $_file"
			printf "%s\t%s\t%s\t%s\t0\t0\n" "$fs_path" "$mount_point" "$fs_type" "$opts" | \
				tee -a "$_file"
		fi
	done
}

create_staged_fs()
{
	cleanup_staged_fs

	tell_status "stage jail filesystem setup"

	PROVISION_TIMESTAMP="$(date -uIminutes)"
	PROVISION_TIMESTAMP="${PROVISION_TIMESTAMP%+*}"

	echo "zfs clone $BASE_SNAP $ZFS_JAIL_VOL/stage"
	zfs clone "$BASE_SNAP" "$ZFS_JAIL_VOL/stage" || exit 1

	if [ ! -d "$STAGE_MNT/data" ]; then
		tell_status "creating $STAGE_MNT/data"
		mkdir "$STAGE_MNT/data" || exit 1
	fi

	stage_sysrc hostname="$1"
	if [ -f "$STAGE_MNT/usr/local/etc/ssmtp/ssmtp.conf" ]; then
		sed_inplace -e "/^hostname=/ s/_HOSTNAME_/$1/" \
			"$STAGE_MNT/usr/local/etc/ssmtp/ssmtp.conf"
	fi

	assure_ip6_addr_is_declared "$1"
	stage_resolv_conf
	install_minimal_hosts
	for _dma_conf in "$STAGE_MNT/usr/local/etc/dma/dma.conf" "$STAGE_MNT/etc/dma/dma.conf"; do
		if [ -f "$_dma_conf" ]; then
			echo "MASQUERADE $1@$TOASTER_MAIL_DOMAIN" >> "$_dma_conf"
			break
		fi
	done

	# snapshot existing data volume before provisioning
	if zfs_filesystem_exists "$ZFS_DATA_VOL/$1"; then
		[ "${ZFS_SNAPSHOT_DATA:-0}" = 0 ] ||
			[ "$(zfs list -Hpo written "$ZFS_DATA_VOL/$1")" = 0 ] ||
				zfs snapshot "$ZFS_DATA_VOL/$1@before-$PROVISION_TIMESTAMP"
	else
		zfs_create_fs "$ZFS_DATA_VOL/$1" "$ZFS_DATA_MNT/$1"
	fi

	adopt_jail_host_etc "$1"
	install_fstab "$1"
	install_pfrule "$1"
	echo
}

# a copy, so a failed run leaves the old jail bootable
adopt_jail_host_etc()
{
	local _old="$ZFS_DATA_MNT/$1/etc/pf.conf.d"
	local _new; _new="$(get_jail_host_etc "$1")/pf.conf.d"
	local _tmp="$_new.adopting"

	if [ -L "$_old" ] || [ ! -d "$_old" ]; then return 0; fi
	if [ -d "$_new" ]; then return 0; fi

	tell_status "adopting $_old into $_new"
	rm -rf "$_tmp"
	install -d -m 0755 "$_tmp" || exit 1

	local _f
	for _f in allow.conf binat.conf filter.conf nat.conf rdr.conf; do
		adopt_pf_file "$_old" "$_tmp" "$_f"
		adopt_pf_file "$_old" "$_tmp" "$_f.mt6"
	done

	# pfrule.sh globs *.table
	for _f in "$_old"/*.table "$_old"/*.table.mt6; do
		adopt_pf_file "$_old" "$_tmp" "${_f##*/}"
	done

	mv "$_tmp" "$_new" || exit 1
}

# a link would still resolve into the volume the jail writes
adopt_pf_file()
{
	if [ -L "$1/$3" ]; then
		tell_status "WARNING: not adopting symlink $1/$3"
		return 0
	fi
	if [ ! -f "$1/$3" ]; then return 0; fi

	local _mode=0644
	case "$3" in *.mt6) _mode=0600 ;; esac

	install -m "$_mode" "$1/$3" "$2/$3" || exit 1
}

retire_jail_host_etc()
{
	local _old="$ZFS_DATA_MNT/$1/etc"

	# removing what a conf names leaves that jail unbootable
	local _stale; _stale=$(grep -lsF "$_old/" /etc/jail.conf /etc/jail.conf.d/*.conf 2>/dev/null || true)
	if [ -n "$_stale" ]; then
		tell_status "WARNING: keeping $_old, still named in:"
		echo "$_stale" | while read -r _f; do echo "    $_f"; done
		echo "  repoint those at $(get_jail_host_etc "$1") and re-run to finish the move"
		echo
		return 0
	fi

	for _f in fstab fstab.stage; do
		if [ -f "$_old/$_f" ]; then
			tell_status "$_old/$_f has moved to $(get_jail_host_etc "$1")/$_f"
			rm -f "$_old/$_f"
		fi
	done

	if [ ! -d "$_old/pf.conf.d" ]; then return 0; fi

	local _new; _new="$(get_jail_host_etc "$1")/pf.conf.d"
	local _unadopted; _unadopted=$(list_unadopted_pf_files "$_old/pf.conf.d" "$_new")
	if [ -n "$_unadopted" ]; then
		tell_status "WARNING: keeping $_old/pf.conf.d, these differ from $_new:"
		echo "$_unadopted" | while read -r _f; do echo "    $_f"; done
		echo "  merge any custom rules into $_new, then remove $_old/pf.conf.d"
		echo
		return 0
	fi

	tell_status "$_old/pf.conf.d has moved to $_new"
	rm -rf "$_old/pf.conf.d"
}

# A file matching its .mt6 shadow was generated, so a regenerated copy loses nothing
list_unadopted_pf_files()
{
	local _f _name
	for _f in "$1"/*; do
		if [ -L "$_f" ] || [ ! -f "$_f" ]; then continue; fi
		_name="${_f##*/}"
		case "$_name" in *.mt6|pfrule.sh) continue ;; esac
		if cmp -s "$_f" "$2/$_name" || cmp -s "$_f" "$_f.mt6"; then continue; fi
		echo "$_name"
	done
}

start_staged_jail()
{
	local _name=${1:-"$SAFE_NAME"}
	local _path=${2:-"$STAGE_MNT"}

	local _mount=""
	[ "$_name" = "base" ] || _mount="mount.fstab=$(get_jail_host_etc "$_name")/fstab.stage"

	tell_status "stage jail $_name startup"

	[ "$(sysctl -n security.jail.jailed)" != 1 ] || JAIL_DEVFS_RULESET=0

	# shellcheck disable=2086
	jail -c \
		name=stage \
		host.hostname="$_name" \
		path="$_path" \
		interface="$JAIL_NET_INTERFACE" \
		ip4.addr="$(get_jail_ip4 stage)" \
		ip6.addr="$(get_jail_ip6 stage)" \
		exec.start="/bin/sh /etc/rc" \
		exec.stop="/bin/sh /etc/rc.shutdown" \
		mount.devfs \
		$_mount \
		devfs_ruleset="$JAIL_DEVFS_RULESET" \
		$JAIL_START_EXTRA

	# base has no pkg yet, and its snapshot must not depend on bsd_cache
	if [ "$_name" != "base" ]; then enable_bsd_cache; fi
	configure_pkg_extra "$_path"

	tell_status "updating pkg database"
	pkg -j stage update
}

tell_settings()
{
	echo; echo "   ***   Configured $1 settings:   ***"; echo

	# Admins are asked to paste provisioning output into issue reports, so show
	# that a credential is set without showing it. An empty value prints bare,
	# which is what you want to see when a setting is missing. The || guards a
	# prefix with no settings at all, which would otherwise end a set -e script.
	set | grep "^$1_" \
		| sed -E 's/(KEY|PASS|PASSWD|PASSWORD|SECRET|TOKEN|DSN)=.+/\1=[redacted]/' \
		|| true

	echo
	if [ -t 0 ] && [ "$MT6_TEST_ENV" != "1" ]; then sleep 2; fi
}

proclaim_success()
{
	echo; echo "Success! A new '$1' jail is provisioned"; echo
}

stage_clear_caches()
{
	for _c in "$STAGE_MNT/var/cache/pkg" "$STAGE_MNT/var/db/freebsd-update"
	do
		if [ -d "$_c" ]; then
			echo "clearing cache ($_c)"
			rm -rf "${_c:?}"/*
		fi
	done
}

stage_resolv_conf()
{
	if ! jail_is_running dns; then return; fi

	tell_status "configuring DNS for local recursor"
	echo "nameserver $(get_jail_ip4  dns)" >  "$STAGE_MNT/etc/resolv.conf"
	echo "nameserver $(get_jail_ip6 dns)" >> "$STAGE_MNT/etc/resolv.conf"
}

seed_pkg_audit()
{
	if [ "$TOASTER_PKG_AUDIT" = "1" ]; then
		tell_status "installing FreeBSD package audit database"
		stage_exec /usr/sbin/pkg audit -F || echo ''
	fi
}

promote_staged_jail()
{
	seed_pkg_audit
	tell_status "promoting jail $1"
	stop_jail stage
	stage_clear_caches
	stage_unmount
	ipcrm -W

	rename_staged_to_ready "$1"

	stop_jail "$1"

	rename_active_to_last "$1"
	rename_ready_to_active "$1"
	add_jail_conf "$1"
	#add_automount "$1"
	[ "$ZFS_SNAPSHOT_PROVISIONED" = 0 ] ||
		zfs snapshot "$ZFS_JAIL_VOL/$1@provisioned"

	tell_status "service jail start $1"
	service jail start "$1" || exit 1

	retire_jail_host_etc "$1"

	enable_jail "$1"
	proclaim_success "$1"
}

stage_pkg_install()
{
	echo "pkg -j $SAFE_NAME install -y $*"
	pkg -j "$SAFE_NAME" install -y "$@"
}

# /usr/ports is nullfs mounted into the staged jail from the host, so it is the
# host's tree that a port build needs, and an unpopulated one fails deep inside
# make(1) with nothing pointing at the cause.
assure_ports_tree()
{
	local _ports=${1:-"/usr/ports"}

	if [ -f "$_ports/Makefile" ]; then return; fi

	fatal_err "$_ports is not a populated ports tree. Fill it with either:

    pkg install -y gitup && gitup ports

    pkg install -y git-lite && git clone https://github.com/freebsd/freebsd-ports.git $_ports"
}

stage_port_install()
{
	# $1 is the port directory (eg: mail/dovecot)

	assure_ports_tree

	stage_pkg_install pkgconf portconfig

	stage_exec make -C "/usr/ports/$1" reinstall clean || return 1

	tell_status "port $1 installed"
}

stage_sysrc()
{
	# don't use -j as this is oft called when jail is not running
	echo "sysrc -R $STAGE_MNT $*"
	sysrc -R "$STAGE_MNT" "$@"
}

stage_make_conf()
{
	if grep -s "$1" "$STAGE_MNT/etc/make.conf"; then
		echo "preserving make.conf settings"
		return
	fi

	tell_status "setting $1 make.conf options"
	echo "$2" | tee -a "$STAGE_MNT/etc/make.conf" || exit
}

stage_exec()
{
	echo "jexec $SAFE_NAME $*"
	jexec "$SAFE_NAME" "$@"
}

stage_listening()
{
	local _port=${1:-"25"}
	local _max_tries=${2:-"3"}
	local _sleep=${3:-"1"}
	local _try=0

	echo; echo -n "checking for port $_port listening in staged jail..."

	until port_is_listening "$_port"; do
		_try=$((_try + 1))

		if [ "$_try" -gt "$_max_tries" ]; then
			echo "FAILED"
			exit 1
		fi
		echo -n "."
		sleep "$_sleep"
	done

	echo "OK"; echo
}

stage_test_running()
{
	echo "checking for process $1 in staged jail"
	pgrep -j stage "$1" || exit
	echo "ok"
}

freebsd_release_url_base()
{
	if [ "$(freebsd_major)" -lt "13" ]; then
		echo "http://ftp-archive.freebsd.org/pub/FreeBSD-Archive/old-releases"
	else
		echo "ftp://ftp.freebsd.org/pub/FreeBSD/releases"
	fi
}

stage_fbsd_package()
{
	local _dest="$2" _file_uri
	if [ -z "$_dest" ]; then _dest="$STAGE_MNT"; fi

	_file_uri="$(freebsd_release_url_base)/$(uname -m)/$FBSD_REL_VER/$1.txz"
	tell_status "downloading $_file_uri"
	fetch -m "$_file_uri" || exit
	echo "done"

	tell_status "extracting FreeBSD package $1.tgz to $_dest"
	tar -C "$_dest" -xpJf "$1.txz" || exit
	echo "done"
}

stage_fbsd_pkgbase()
{
	local _dest="$2"
	if [ -z "$_dest" ]; then _dest="$STAGE_MNT"; fi

	local _abi _major _minor _rel _branch _fingerprints _repo_dir
	_major="$(uname -r | cut -f1 -d.)"
	_abi="FreeBSD:${_major}:$(uname -p)"
	_minor="$(echo "$FBSD_REL_VER" | cut -f2 -d. | cut -f1 -d-)"
	_rel="${FBSD_REL_VER%%-*}"
	_branch="$TOASTER_BASE_PKG_BRANCH"
	if [ -z "$_branch" ]; then _branch="base_release_${_minor}"; fi

	# base_release_* repos are signed with the pkgbase-<major> fingerprints;
	# base_latest/base_weekly use the standard pkg fingerprints.
	case "$_branch" in
		base_release_*) _fingerprints="/usr/share/keys/pkgbase-${_major}" ;;
		*)              _fingerprints="/usr/share/keys/pkg" ;;
	esac

	# persisted so the base jail can later update its base with `pkg upgrade`
	_repo_dir="$_dest/usr/local/etc/pkg/repos"
	mkdir -p "$_repo_dir"
	store_config "$_repo_dir/FreeBSD-base.conf" "overwrite" <<EO_BASE_REPO
FreeBSD-base: {
  url: "pkg+https://pkg.freebsd.org/\${ABI}/${_branch}",
  mirror_type: "srv",
  signature_type: "fingerprints",
  fingerprints: "${_fingerprints}",
  enabled: yes
}
EO_BASE_REPO

	# with --rootdir, pkg resolves the fingerprints path inside the rootdir.
	# Seed the signing keys: copy from the host when present, else fetch the
	# official bootstrap package (pkgbase-<major> keys ship with no base.txz).
	if [ ! -d "$_dest$_fingerprints" ]; then
		if [ -d "$_fingerprints" ]; then
			mkdir -p "$_dest$(dirname "$_fingerprints")"
			cp -R "$_fingerprints" "$_dest$(dirname "$_fingerprints")/"
		else
			tell_status "bootstrapping pkgbase signing keys"
			pkg --rootdir "$_dest" -o ABI="$_abi" -o IGNORE_OSVERSION=yes \
				add -f "https://pkg.freebsd.org/${_abi}/${_branch}/FreeBSD-pkg-bootstrap-${_rel}.pkg" || exit
		fi
	fi

	tell_status "installing FreeBSD base packages ($_branch, $_abi) to $_dest"
	pkg --rootdir "$_dest" --repo-conf-dir "$_repo_dir" \
		-o ABI="$_abi" -o IGNORE_OSVERSION=yes \
		install -y --repository FreeBSD-base FreeBSD-set-base-jail FreeBSD-set-devel || exit
	echo "done"
}

stage_setup_tls()
{
	install -d -m 0755 "$STAGE_MNT/etc/ssl/certs"
	install -d -m 0700 "$STAGE_MNT/etc/ssl/private"
	install_tls_pair "$STAGE_MNT/etc/ssl/certs/${TOASTER_HOSTNAME}.pem" \
		"$STAGE_MNT/etc/ssl/private/${TOASTER_HOSTNAME}.pem"
}

stage_enable_newsyslog()
{
	tell_status "enabling newsyslog"
	sysrc -f "$STAGE_MNT/etc/rc.conf" newsyslog_enable=YES
	if [ ! -d "$STAGE_MNT/usr/local/etc/newsyslog.conf.d" ]; then
		mkdir "$STAGE_MNT/usr/local/etc/newsyslog.conf.d"
	fi
	sed_inplace \
		-e '/^#0.*newsyslog/ s/^#0/0/' \
		"$STAGE_MNT/etc/crontab"

	# <compress> arrived in FreeBSD 15 and applies only to the entries parsed
	# after it. Legacy is the default, and 15.0 mishandles an explicit
	# "<compress> legacy", so that value is never written.
	if [ "$NEWSYSLOG_COMPRESSION_METHOD" != legacy ] \
		&& [ "$(freebsd_major "$STAGE_MNT")" -gt 14 ]; then
		sed_inplace '1i\
<compress> '"$NEWSYSLOG_COMPRESSION_METHOD" "$STAGE_MNT/etc/newsyslog.conf"
	fi
}

unmount_data()
{
	# $1 is ZFS fs (eg: /data/mysql)
	local _data_vol; _data_vol="$ZFS_DATA_VOL/$1"

	if ! zfs_filesystem_exists "$_data_vol"; then return; fi

	local _data_mp="$STAGE_MNT/data"

	local _target
	for _target in $(mount -t nullfs | awk '{print $3}' | sort -r); do
		case "$_target" in "$_data_mp"|"$_data_mp"/*)
			echo umount -t nullfs "$_target"
			umount -t nullfs "$_target"
			;;
		esac
	done
}

fetch_and_exec()
{
	mt6-fetch provision "$1.sh"
	sh "provision/$1.sh"
}

install_sentry()
{
	if [ -z "$TOASTER_SENTRY" ]; then
		echo "TOASTER_SENTRY unset, skipping sentry"
		return
	fi

	tell_status "installing sentry"
	stage_pkg_install perl5 p5-Net-IP
	stage_exec mkdir /var/db/sentry || exit
	stage_exec fetch -o /var/db/sentry/sentry.pl --no-verify-peer https://raw.githubusercontent.com/msimerson/sentry/master/sentry.pl
	stage_exec perl /var/db/sentry/sentry.pl --update

	if [ -n "$TOASTER_NRPE" ]; then
		tell_status "installing nagios sentry plugin"
		stage_pkg_install nagios-plugins || exit
		stage_exec fetch -o /usr/local/libexec/nagios/check_sentry $TOASTER_SRC_URL/contrib/check_sentry
	fi
}

provision_mt6()
{
	for _j in host base dns mysql redis clamav dcc geoip vpopmail rspamd spamassassin dovecot haraka haproxy webmail roundcube snappymail mailtest; do
		fetch_and_exec "$_j" || break
	done
}

provision_skeleton()
{
	if [ -z "$3" ]; then
		echo "Usage:"; echo; echo "provision skel NAME IPv4 IPv6"; echo
		return
	fi

	mt6-fetch provision "skel.sh"
	sed -e "s/_skel/_$2/g" -e "s/ skel/ $2/g" provision/skel.sh > "provision/$2.sh"

	local _ucl
	_ucl="$(get_jail_data dns)/unbound.conf.local"
	if ! grep -qs "$2" "$_ucl"; then
		tell_status "adding DNS for $2"
		tee -a "$_ucl" <<EO_UB_CONF

	local-data: "$2		A $3"
	local-data: "$2		AAAA $4"
	local-data: "$(echo "$3" | awk '{split($1,a,".");printf("%s.%s.%s.%s",a[4],a[3],a[2],a[1])}').in-addr.arpa	PTR $2"
	local-data: "$(echo "$4" | sed -e 's/://g' | rev | sed -e 's/./&./g')ip6.arpa	PTR $2"

EO_UB_CONF
		jexec dns service unbound reload
	fi

	sh "provision/$2.sh"
}

provision()
{
	for _var in JAIL_START_EXTRA JAIL_CONF_EXTRA JAIL_FSTAB; do
		unset "$_var"
	done

	case "$1" in
		host) fetch_and_exec "$1"; return;;
		web)  for _j in haproxy webmail roundcube snappymail; do fetch_and_exec "$_j"; done
			return;;
		mt6)  provision_mt6; return;;
	esac

	if ! get_jail_ip4 "$1"; then
		if [ "$1" = "skel" ]; then
			provision_skeleton "$@"
		else
			echo "unknown jail $1"
		fi
		return
	fi

	fetch_and_exec "$1"
}

unprovision_last()
{
	for _j in $JAIL_ORDERED_LIST; do
		if zfs_filesystem_exists "$ZFS_JAIL_VOL/$_j.last"; then
			tell_status "destroying $ZFS_JAIL_VOL/$_j.last"
			zfs destroy "$ZFS_JAIL_VOL/$_j.last@provisioned" || true
			zfs destroy "$ZFS_JAIL_VOL/$_j.last"
		fi
	done
}

unprovision_filesystem()
{
	for suffix in ready last; do
		if zfs_filesystem_exists "$ZFS_JAIL_VOL/$1.$suffix"; then
			tell_status "destroying $ZFS_JAIL_VOL/$1.$suffix"
			zfs destroy "$ZFS_JAIL_VOL/$1.$suffix@provisioned" || true
			zfs destroy "$ZFS_JAIL_VOL/$1.$suffix" || return 1
		fi
	done

	if [ -e "$ZFS_JAIL_VOL/$1/dev/null" ]; then
		umount -t devfs "$ZFS_JAIL_VOL/$1/dev" || return 1
	fi

	if zfs_filesystem_exists "$ZFS_DATA_VOL/$1"; then
		tell_status "destroying $ZFS_DATA_MNT/$1"
		unmount_data "$1" || return 1
		zfs destroy "$ZFS_DATA_VOL/$1" || return 1
	fi

	if zfs_filesystem_exists "$ZFS_JAIL_VOL/$1"; then
		tell_status "destroying $ZFS_JAIL_VOL/$1"
		zfs destroy "$ZFS_JAIL_VOL/$1@provisioned" || return 1
		zfs destroy "$ZFS_JAIL_VOL/$1" || return 1
	fi
}

unprovision_filesystems()
{
	for _j in $JAIL_ORDERED_LIST; do
		unprovision_filesystem "$_j" || return 1
	done

	if zfs_filesystem_exists "$ZFS_JAIL_VOL"; then
		tell_status "destroying $ZFS_JAIL_VOL"
		zfs destroy "$ZFS_JAIL_VOL" || return 1
	fi

	if zfs_filesystem_exists "$ZFS_DATA_VOL"; then
		tell_status "destroying $ZFS_DATA_VOL"
		zfs destroy "$ZFS_DATA_VOL" || return 1
	fi

	if zfs_filesystem_exists "$BASE_VOL"; then
		tell_status "destroying $BASE_VOL"
		zfs destroy -r "$BASE_VOL" || return 1
	fi
}

valid_jail_name()
{
	case "$1" in
		""|.|..|*[!A-Za-z0-9_.-]*) return 1 ;;
	esac
}

unprovision_etc()
{
	if [ -z "$MT6_ETC" ] || ! valid_jail_name "$1"; then return 0; fi

	local _etc; _etc=$(get_jail_host_etc "$1")
	if [ ! -d "$_etc" ]; then return 0; fi

	tell_status "rm -r $_etc"
	rm -r -- "$_etc"
}

unprovision_files()
{
	for _f in /etc/jail.conf /etc/pf.conf /usr/local/sbin/jailmanage; do
		if [ -f "$_f" ]; then
			tell_status "rm $_f"
			rm "$_f"
		fi
	done

	if [ -n "$MT6_ETC" ] && [ "$MT6_ETC" != "/" ] && [ -d "$MT6_ETC" ]; then
		tell_status "rm -r $MT6_ETC"
		rm -r -- "$MT6_ETC"
	fi

	if grep -q "^$JAIL_NET_PREFIX" /etc/hosts; then
		sed_inplace -e "/^$JAIL_NET_PREFIX.*/d" /etc/hosts
	fi
}

unprovision_rc()
{
	if ! valid_jail_name "$1"; then return 0; fi

	tell_status "disabling jail $1 startup"
	sysrc jail_list-=" $1"
	sysrc -f /etc/periodic.conf security_status_pkgaudit_jails-=" $1"

	if [ -f "/etc/jail.conf.d/$1.conf" ]; then
		tell_status "deleting /etc/jail.conf.d/$1.conf"
		rm -- "/etc/jail.conf.d/$1.conf"
	fi
}

unprovision()
{
	if [ -n "$1" ]; then

		if [ "$1" = "last" ]; then
			unprovision_last
			return
		fi

		service jail stop stage "$1"
		unprovision_filesystem "$1" || return 1
		unprovision_rc "$1"
		unprovision_etc "$1"
		return
	fi

	service jail stop
	sleep 1

	ipcrm -W
	unprovision_filesystems
	unprovision_files
	for _j in $JAIL_ORDERED_LIST; do unprovision_rc "$_j"; done
	echo "done"
}

# shellcheck disable=3044,3018
onexit() { while caller $((n++)); do :; done; }

if [ "$TOASTER_BUILD_DEBUG" = "1" ]; then
	trap onexit EXIT
fi
