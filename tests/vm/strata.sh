#!/bin/bash
# In the VM: Strata's real services and helper, as installed from the signed app
export GNUPGHOME=/root/gpg
check() { local name=$1; shift; local out; if out=$("$@" 2>&1); then echo "PASS $name"; else echo "FAIL $name: $(echo "$out" | tail -3 | tr '\n' ' ' | cut -c1-300)"; fi; }
ID=com.oculusdesktop.strata; HOME_=/var/home/spikeu
U=(runuser -u spikeu -- env XDG_RUNTIME_DIR=/run/user/1001 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1001/bus)
S=(busctl call com.oculusdesktop.AppServices /com/oculusdesktop/AppServices com.oculusdesktop.AppServices)
printf '[Application]\nname=%s\n[Instance]\napp-path=/var/lib/flatpak/app/%s/x86_64/master/c/files\n' $ID $ID >/root/flatpak-info; chmod 644 /root/flatpak-info; cp /root/flatpak-info /tmp/strata-info; chmod 644 /tmp/strata-info
# The app: a process that has the app's /.flatpak-info, as one in its sandbox does
A=("${U[@]}" bwrap --ro-bind /usr /usr --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib64 /lib64 --ro-bind /etc /etc --proc /proc --dev /dev --bind /run /run --ro-bind /tmp/strata-info /.flatpak-info
   busctl --user --timeout=90 call com.oculusdesktop.Services.$ID.manager /com/oculusdesktop/Strata com.oculusdesktop.Strata)
app() { "${A[@]}" "$@"; }
has() { local text=$1; shift; local out; out=$("$@" 2>&1); echo "$out"; grep -q -- "$text" <<<"$out"; }

printf 'polkit.addRule(function(a, s) { if (s.user == "spikeu" && a.id.indexOf("com.") == 0) return "yes"; });\n' >/etc/polkit-1/rules.d/00-strata-test.rules
APPDIR=/var/lib/flatpak/app/$ID; rm -rf $APPDIR
C=$APPDIR/x86_64/stable/c1; mkdir -p $C/files/share/oculus-service $C/files/libexec
ln -s c1 $APPDIR/x86_64/stable/active; ln -s x86_64/stable $APPDIR/current
cp /root/strata/data/policy.ini $C/files/share/oculus-service/; cp /root/strata/service/strata-{helper,service} $C/files/libexec/
(cd $C/files && sha256sum share/oculus-service/policy.ini libexec/* >share/oculus-service/files.sha256 && gpg -q --batch --yes --detach-sign -o share/oculus-service/files.sig share/oculus-service/files.sha256)
python3 -c "from gi.repository import GLib; open('$C/deploy','wb').write(GLib.Variant('(ssasta{sv})', ('oculus', 'c', [], 0, {})).get_data_as_bytes().get_data())"
touch /var/lib/flatpak/.changed; sleep 4
digest=$("${S[@]}" Review s $ID | grep -o '\\"digest\\":\\"[0-9a-f]*' | grep -o '[0-9a-f]\{64\}')
"${U[@]}" "${S[@]}" Approve ss $ID "$digest"; sleep 4
"${U[@]}" systemctl --user daemon-reload; "${U[@]}" busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ReloadConfig >/dev/null; sleep 2
check units-there test -e /etc/systemd/user/oas-${ID}_manager.service

rm -rf $HOME_/docs; "${U[@]}" mkdir -p $HOME_/docs/sub; "${U[@]}" sh -c "echo original >$HOME_/docs/report; echo keep >$HOME_/docs/sub/deep; echo gone >$HOME_/docs/gone"
check create has 'manual-' app CreateSnapshot s first
name=$(ls /var/home/.oculus-store/$ID/1001 2>/dev/null | grep ^manual | head -1)
check status has 'supported.*true.*first' app GetStatus
"${U[@]}" sh -c "echo edited-since >$HOME_/docs/report; rm $HOME_/docs/gone"
check list-root has 'docs' app ListDirectory ss "$name" ""
check list-changes has 'changed' app ListDirectory ss "$name" docs
check list-deleted has 'deleted' app ListDirectory ss "$name" docs
check restore-deleted app Restore ss "$name" docs/gone
owner() { stat -c '%U %C' "$1" | sed 's/ [a-z_]*:/ /'; }
check restored-owner test "$(owner $HOME_/docs/gone)" = "$(owner $HOME_/docs/sub/deep)"
check restore-over has 'before restore' app Restore ss "$name" docs/report
check restored-content grep -qx original $HOME_/docs/report
check newer-kept grep -qx edited-since "$HOME_/docs/report (before restore)"
check escape-refused has 'Error\|Not' app Restore ss "$name" ../../etc/passwd
check browse app Browse s "$name"
view=/run/oculus-strata/1001/$name
check browse-readable "${U[@]}" cat $view/docs/report
check browse-read-only bash -c "! ${U[*]} touch $view/docs/x"
check other-program-refused has 'Access denied' "${U[@]}" busctl --user call com.oculusdesktop.Services.$ID.manager /com/oculusdesktop/Strata com.oculusdesktop.Strata GetStatus

check prepare-schedule app PrepareSchedule s hourly
T=("${U[@]}" systemctl --user start oas-${ID}_snapshot@hourly.service)
count() { ls /var/home/.oculus-store/$ID/1001 | grep -c "^hourly-"; }
check timer-snapshot "${T[@]}"
check timer-snapshot-made test "$(count)" = 1
sleep 1; "${T[@]}"; check unchanged-skipped test "$(count)" = 1
sleep 1; "${U[@]}" sh -c "echo more >$HOME_/docs/more"; "${T[@]}"; check changed-kept test "$(count)" = 2
app SetRetention su hourly 1 >/dev/null; sleep 1; "${U[@]}" rm $HOME_/docs/more; "${T[@]}"; check pruned test "$(count)" = 1

# A home whose files have another owner on disk than the account, as an encrypted account's can
btrfs -q subvolume snapshot /var/home/.oculus-store/$ID/1001/$name /var/home/.oculus-store/$ID/1001/manual-20200101-000000
chown -R 65534:65534 /var/home/.oculus-store/$ID/1001/manual-20200101-000000
check other-owner-listed has 'report' app ListDirectory ss manual-20200101-000000 docs
# Every snapshot is opened at once for a history, whoever its files belong to on disk
check history has 'present' app History s docs/report
check history-across-owners has 'since[^0-9]*1577836800' app History s docs/report
check history-folder has 'folder' app History s docs
check history-of-nothing has 'versions[^0-9a-z]*\[\]' app History s docs/never
check history-outside-refused has 'Error\|Not' app History s ../etc/passwd
check browse-folder app BrowseFolder ss "$name" docs
"${U[@]}" rm $HOME_/docs/sub/deep
check other-owner-restored app Restore ss manual-20200101-000000 docs/sub/deep
check other-owner-belongs-to-user test "$(stat -c %U $HOME_/docs/sub/deep)" = spikeu
# Files opens it through a mount that translates the owner, which takes more of the helper's rights than reading it
check other-owner-browsed app Browse s manual-20200101-000000
view=/run/oculus-strata/1001/manual-20200101-000000
check other-owner-browse-readable "${U[@]}" cat $view/docs/report
check other-owner-browse-shown-as-user test "$("${U[@]}" stat -c %U $view/docs/report)" = spikeu

check delete app DeleteSnapshot s manual-20200101-000000
check deleted test ! -e /var/home/.oculus-store/$ID/1001/manual-20200101-000000

"${U[@]}" sh -c "echo after-snapshot >$HOME_/docs/report; echo new >$HOME_/docs/new; echo today >$HOME_/.identity-test"
check rollback-scheduled app ScheduleRollback s "$name"
check rollback-pending has "rollback.*$name" app GetStatus
check rollback-waits grep -qx after-snapshot $HOME_/docs/report
check rollback-runs /usr/libexec/oculus-app-services/oculus-app-servicesd --boot
check rolled-back grep -qx original $HOME_/docs/report
check new-file-gone test ! -e $HOME_/docs/new
check account-files-kept grep -qx today $HOME_/.identity-test
before=$(ls -d /var/home/.oculus-store/$ID/1001/before-* 2>/dev/null | head -1)
check earlier-home-kept grep -qx new "$before/docs/new"
check still-subvolume test "$(stat -c %i $HOME_)" = 256
check home-owner test "$(stat -c %U $HOME_)" = spikeu

rm -rf $APPDIR; touch /var/lib/flatpak/.changed; sleep 6
check uninstall-removes-automatic test -z "$(ls /var/home/.oculus-store/$ID/1001 | grep ^hourly)"
check uninstall-keeps-manual test -d /var/home/.oculus-store/$ID/1001/$name
rm -f /etc/polkit-1/rules.d/00-strata-test.rules /tmp/strata-info
