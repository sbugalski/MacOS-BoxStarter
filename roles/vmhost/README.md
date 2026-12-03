# Rola vmhost

Mac mini (Apple Silicon, macOS 26+, Ethernet, bez monitora) jako host maszyn wirtualnych Lima/QEMU uruchamianych przy starcie systemu, bez logowania użytkownika. Architektura, uzasadnienia i testy: [README repozytorium](../../README.md#host-maszyn-wirtualnych).

## Co robi

| Plik zadań | Zakres |
|---|---|
| `preflight.yml` | asercje systemu, kont i instancji, wykrycie Ethernetu |
| (rola `homebrew`) | `lima`, `qemu` jako właściciel Homebrew |
| `lima_version.yml` | Lima >= 2.0 |
| `service_account.yml` | konto `vmsvc` (`ansible.builtin.user`, ukryte, losowe hasło), kontrola `admin` i FileVault, grupy `vmshare` i `limanet` |
| `share.yml` | katalogi udziałów: `2770`, grupa `vmshare`, dziedziczony ACL; woluminy zewnętrzne: montowanie i własność |
| `network.yml`, `socket_vmnet.yml` | socket_vmnet ze źródeł, `networks.yaml`, `/etc/sudoers.d/lima` (walidacja `visudo`) |
| `wrapper.yml` | `/usr/local/libexec/boxstarter/lima-start` |
| `instance.yml`, `instance_drift.yml`, `reconfigure.yml` | `limactl create`, wykrywanie różnic względem `lima.yaml`, `limactl edit` przy `allow_restart` |
| `launchd.yml`, `launchd_reload.yml` | LaunchDaemon `local.lima.<nazwa>`, `bootstrap`/`bootout`/`kickstart` |
| `verify.yml` | `Running` w `vmhost_start_timeout`, adres IP i MAC gościa |
| `login.yml` | usuwa `autoLoginUser` i `/etc/kcpassword` |
| `filevault.yml` | tylko raport |
| `ssh.yml` | grupa `com.apple.access_ssh` (administrator + `vmhost_ssh_extra_users`) |
| `power.yml` | `pmset -a` tylko dla wartości różnych od `pmset -g custom` |
| `data_volume.yml` | opcjonalny zaszyfrowany wolumin APFS (`-stdinpassphrase`) |
| `summary.yml` | VM (IP, MAC, panel, SSH), zmiany oczekujące, kroki ręczne, stan zapory |

Rola nie zmienia zapory: wyjątek dla `limactl` w trybie portforward zgłasza inventory (`firewall_exceptions_vmhost`), stosuje go rola `firewall` ([konwencja](../../docs/conventions.md#zapora-jak-role-zgłaszają-wyjątki)).

## Zmienne

Pełna lista z typami: `meta/argument_specs.yml`, wartości domyślne: `defaults/main.yml`. Najważniejsze:

| Zmienna | Domyślnie | Opis |
|---|---|---|
| `vmhost_admin_user` | (wymagana) | administrator: właściciel Homebrew, SSH, dostęp do udziałów |
| `vmhost_service_user` | `vmsvc` | konto uruchamiające Lima; także nazwa użytkownika w gościu |
| `vmhost_instances` | `[]` | lista instancji, pola jak w `vmhost_instance_defaults` |
| `vmhost_guest_authorized_keys` | `[]` | klucze publiczne dopisywane w gościu przy każdym starcie |
| `vmhost_allow_restart` | `false` | stosuj zmiany konfiguracji do istniejących VM (zatrzymuje je); per instancja `allow_restart` |
| `vmhost_mount_type` | `9p` | typ montowania udziałów |
| `vmhost_share_group_gid` | `3001` | GID grupy `vmshare` na Macu i w gościu |
| `vmhost_bridged_interface` | `""` | interfejs mostu; puste = wykryty Ethernet |
| `vmhost_socket_vmnet_version` | `v1.2.2` | tag socket_vmnet |
| `vmhost_external_enable_ownership` | `false` | `diskutil enableOwnership` dla woluminów zewnętrznych z udziałami |
| `vmhost_mount_wait_timeout` | `300` | ile sekund wrapper czeka na udziały |
| `vmhost_power_settings` | patrz defaults | wartości `pmset -a` |
| `vmhost_data_volume_enabled` | `false` | zaszyfrowany wolumin; hasło `vmhost_data_volume_passphrase` tylko z Vault |

Pola instancji: `name`, `cpus`, `memory_gib`, `disk_gib` (tylko powiększanie), `network` (`bridged` \| `portforward`), `mac_address` (lokalnie administrowany, małe litery), `ssh_port` (wymagany przy portforward), `paas` (`dokploy` \| `coolify` \| `none`), `shares` (`host_path`, `guest_path`, `writable`), `forward_ports` (lista Lima `portForwards`, tylko portforward; domyślnie porty PaaS), `template`, `allow_restart`.

## Decyzje w kodzie

- **Polecenia jako `vmsvc`** idą przez `sudo -n -H -u vmsvc /usr/bin/env PATH=... HOME=...` z zadania roota (`vmhost_as_service_user`), nie przez `become_user` (powód w [conventions](../../docs/conventions.md#uprawnienia))
- **`{{.Status}}`** w `limactl list --format` jest w `vars/main.yml` jako `!unsafe`
- **Idempotencja instancji**: istnienie `~vmsvc/.lima/<nazwa>/lima.yaml`. Różnice liczone na znormalizowanym podzbiorze kluczy (`cpus`, `memory`, `disk`, `mountType`, `mounts`, `networks`, `portForwards`, `ssh.localPort`, `provision`) porównanym z tym, co rola przekazałaby w `--set`. Szablon (`template`) nie jest porównywany: dotyczy tylko tworzenia
- **Sieć bridged** wyłącza automatyczne przekierowanie portów gościa na `127.0.0.1` Maca (`portForwards: [{guestIP: 127.0.0.1, proto: any, ignore: true}]`), bo usługi są dostępne bezpośrednio pod IP VM
- **`limactl sudoers`** generowane jako `vmsvc` (Lima odmawia jako root), instalowane z `visudo -cf`. Reguły przypinają sha256 `socket_vmnet`, więc przebudowa zmienia plik sudoers w tym samym przebiegu
- **Grupa `com.apple.access_ssh`** jest tworzona od razu z członkami (jedno zadanie), żeby nie powstał moment z pustą grupą, który blokuje SSH wszystkim. Rola odmawia działania przez SSH, jeśli konto, którym się łączy, nie trafi do grupy
- **Ograniczenia Ansible**: nie włączy Zdalnego logowania (od macOS 13 wymaga Pełnego dostępu do dysku dla procesu wywołującego `systemsetup -setremotelogin`), nie odblokuje FileVault i nie nada SecureToken. Te kroki trafiają do podsumowania
