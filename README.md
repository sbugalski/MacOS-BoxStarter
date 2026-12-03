# MacOS-BoxStarter

Ansible do konfiguracji moich Maców, bez MDM (żadnego Intune, Apple Business Manager ani profili konfiguracyjnych). Repozytorium jest podzielone na obszary; pierwszy zaimplementowany to **host maszyn wirtualnych na Mac mini** (Lima + QEMU, Dokploy albo Coolify w VM).

| Obszar | Rola | Playbook / tag | Stan |
|---|---|---|---|
| Podstawa: pakiety Homebrew | `homebrew` | `base.yml` / `base`, `homebrew` | gotowy |
| Ustawienia macOS | `macos_defaults` | `base.yml` / `macos_defaults` | szkielet |
| Aplikacje | `apps` | `apps.yml` / `apps` | szkielet |
| Dotfiles | `dotfiles` | `dotfiles.yml` / `dotfiles` | szkielet |
| Host maszyn wirtualnych | `vmhost` | `vmhost.yml` / `vmhost` | gotowy |
| Zapora aplikacji | `firewall` | `firewall.yml` / `firewall` | szkielet (kontrakt wyjątków gotowy) |
| PaaS w VM | `paas_guest` | `paas.yml` / `paas` | gotowy |

Konwencje (nazwy zmiennych, uprawnienia, idempotencja, sekrety, wyjątki zapory): [docs/conventions.md](docs/conventions.md).

## Spis treści

- [Struktura](#struktura)
- [Pierwsze uruchomienie](#pierwsze-uruchomienie)
- [Kroki ręczne](#kroki-ręczne)
- [Host maszyn wirtualnych](#host-maszyn-wirtualnych)
- [Dostęp VM do danych](#dostęp-vm-do-danych)
- [Sieć: dostęp z LAN i Wi-Fi](#sieć-dostęp-z-lan-i-wi-fi)
- [PaaS w VM](#paas-w-vm)
- [Testy do wykonania](#testy-do-wykonania)
- [Diagnostyka](#diagnostyka)

## Struktura

```text
bootstrap.sh                 Homebrew + CLT, uv, ansible-core, ansible-lint, kolekcje
ansible.cfg, requirements.yml
inventory/
  hosts.yml                  grupy: macs, vm_hosts, paas_guests
  group_vars/<grupa>/main.yml          zmienne jawne
  group_vars/<grupa>/vault.yml.example wzorzec sekretów (vault.yml szyfrowany Vaultem)
  host_vars/<host>/main.yml
playbooks/
  site.yml                   importuje wszystkie obszary
  base.yml apps.yml dotfiles.yml vmhost.yml firewall.yml paas.yml
roles/
  homebrew vmhost paas_guest                 zaimplementowane
  macos_defaults apps dotfiles firewall      szkielety z README i TODO
docs/conventions.md
```

## Pierwsze uruchomienie

Bootstrap to skrypt shell, nie Ansible: Ansible potrzebuje Pythona i gita, a na czystym macOS `/usr/bin/python3` i `git` są dostępne dopiero po instalacji Command Line Tools.

1. Na Macu, z konta administratora (z monitorem albo przez Udostępnianie ekranu przy pierwszej konfiguracji):

   ```bash
   git clone <adres-repozytorium> ~/MacOS-BoxStarter   # git z CLT; albo pobierz ZIP
   cd ~/MacOS-BoxStarter
   ./bootstrap.sh
   ```

   Skrypt jest idempotentny: instaluje Homebrew w trybie `NONINTERACTIVE` (instalator dociąga też Command Line Tools), `uv`, potem `uv tool install ansible-core` i `uv tool install ansible-lint`, kolekcje z `requirements.yml`, i wypisuje polecenie uruchomienia playbooka.

2. Uzupełnij inventory: `macs_admin_user` w `inventory/group_vars/macs/main.yml`, `vmhost_instances` i `vmhost_guest_authorized_keys` w `inventory/group_vars/vm_hosts/main.yml`, adres VM w `inventory/host_vars/paas-vm/main.yml`.

3. Sekrety (opcjonalnie):

   ```bash
   cp inventory/group_vars/macs/vault.yml.example inventory/group_vars/macs/vault.yml
   $EDITOR inventory/group_vars/macs/vault.yml
   ansible-vault encrypt inventory/group_vars/macs/vault.yml
   ```

   i odkomentuj `ansible_become_password` w `group_vars/macs/main.yml`. Bez Vault używaj `--ask-become-pass`.

4. Uruchomienie:

   ```bash
   # lokalnie na Macu
   ansible-playbook playbooks/site.yml -l macmini -e boxstarter_local=true --ask-become-pass
   # zdalnie z innego komputera (wymaga Zdalnego logowania na Macu)
   ansible-playbook playbooks/site.yml -l macmini --ask-become-pass
   # jeden obszar
   ansible-playbook playbooks/site.yml -l macmini --tags vmhost --ask-become-pass
   # na sucho
   ansible-playbook playbooks/site.yml -l macmini --check --diff --ask-become-pass
   # PaaS w VM (po utworzeniu VM i rezerwacji DHCP)
   ansible-playbook playbooks/site.yml -l paas-vm --tags paas
   ```

`-e boxstarter_local=true` przełącza `connection: local` i interpreter `{{ ansible_playbook_python }}`; bez niego Ansible łączy się przez SSH jako `macs_admin_user` z `/usr/bin/python3`.

## Kroki ręczne

Ansible ich nie wykona, a rola `vmhost` zgłasza brakujące w podsumowaniu:

- **Zdalne logowanie** (Ustawienia systemowe > Ogólne > Udostępnianie). Bez niego nie ma zdalnego Ansible ani odblokowania FileVault przez SSH. Rola sama ogranicza dostęp do `vmhost_admin_user` (grupa `com.apple.access_ssh`)
- **FileVault**: włącz w Ustawieniach systemowych, klucz odzyskiwania przechowaj poza Makiem (menedżer haseł, wydruk w sejfie). Administrator musi być na `sudo fdesetup list`
- **Rezerwacja DHCP** w routerze dla MAC z `mac_address` każdej VM w trybie bridged
- **Pełny dostęp do dysku**: tylko jeśli test TCC (niżej) wykaże blokadę udziałów z dysku zewnętrznego
- **Sekrety w Vault** i klucz SSH administratora w `vmhost_guest_authorized_keys`

## Host maszyn wirtualnych

### Założenia i decyzje

- Mac mini, Apple Silicon, macOS 26+, Ethernet, bez monitora. Gość: Ubuntu LTS arm64
- **Lima z `vmType: qemu`, uruchamiana przez systemowy LaunchDaemon z `UserName` = konto serwisowe.** Virtualization.framework (Lima vz, Tart, UTM) od macOS 15 wymaga odblokowanego `login.keychain` i sesji graficznej, a Apple nie wspiera go w demonach launchd. QEMU z akceleracją HVF tego nie potrzebuje, więc VM startuje przy uruchomieniu systemu bez logowania żadnego użytkownika. Koszt: QEMU jest wolniejsze od vz przy I/O i nie ma virtiofs
- **Własny plik LaunchDaemon** zamiast `limactl autostart enable --condition=boot --user`: dokumentacja Lima nie wyjaśnia, w którym `LIMA_HOME` szuka instancji przy `--user` innego konta. Własny plist ustawia jawnie `UserName`, `HOME` (czyli `LIMA_HOME=~vmsvc/.lima`), `PATH` z Homebrew i logi
- **Konto serwisowe** `vmsvc`: standardowe, ukryte (`IsHidden=1`), losowe hasło generowane w locie i nigdzie niezapisane, bez SecureToken, więc nie odblokuje FileVault. Rola sprawdza, że nie jest w grupie `admin`, usuwa je z `fdesetup list`, jeśli tam trafiło, i zgłasza SecureToken
- **Bez automatycznego logowania**: rola usuwa `autoLoginUser` i `/etc/kcpassword`. Po zimnym starcie z FileVault administrator łączy się przez SSH (macOS 26+ na Apple Silicon pozwala odblokować FileVault przez SSH przy Ethernecie bez uwierzytelniania 802.1X), system dokańcza start, LaunchDaemony uruchamiają VM
- **Szablon gościa: `template:ubuntu-24.04`.** `template:default` w Lima 2.3 to Ubuntu 26.10 (nie LTS). 24.04 LTS jest na liście testowanych systemów obu instalatorów PaaS; `template:ubuntu-lts` (26.04) to alternatywa po teście. Szablon dotyczy tylko tworzenia instancji

### ansible.builtin.user czy sysadminctl

Konto tworzy `ansible.builtin.user`. Moduł na macOS używa `dscl`: jest idempotentny, wspiera `--check`, ma parametr `hidden`. Wymaga hasła jawnego (ustawia je `dscl . -passwd`, a przy istniejącym koncie zawsze zgłasza zmianę), dlatego `update_password: on_create`: losowe hasło jest ustawiane raz i nigdy nie zapisywane. `sysadminctl -addUser` kończy się błędem dla istniejącego konta (potrzebny osobny warunek), nie ustawia `IsHidden` i może nadać SecureToken, gdy dostanie poświadczenia administratora, czego tu nie chcemy. Hasło w argv przez ułamek sekundy jest w obu przypadkach; `no_log` ukrywa je w logach Ansible.

### Przebieg roli vmhost

1. Asercje: Darwin, arm64, macOS >= 26 (niżej ostrzeżenie), aktywny Ethernet przy sieci bridged (interfejs z `networksetup -listallhardwareports`, nie zakładamy `en0`), administrator w grupie `admin` i różny od konta serwisowego, poprawne definicje instancji
2. `lima` i `qemu` przez rolę `homebrew`; Lima >= 2.0
3. Konto serwisowe, grupy `vmshare` (administrator + konto serwisowe) i `limanet` (tylko konto serwisowe, uprawnione do socket_vmnet)
4. Katalogi udziałów z grupą, `2770` i dziedziczonym ACL
5. Sieć bridged: socket_vmnet, `networks.yaml`, sudoers
6. Wrapper startowy i instancje: `limactl create` jako konto serwisowe; dla istniejących porównanie z `~vmsvc/.lima/<nazwa>/lima.yaml` i `limactl edit` tylko przy różnicy i `allow_restart`
7. LaunchDaemon `/Library/LaunchDaemons/local.lima.<nazwa>.plist` (walidacja `plutil -lint`), przeładowanie handlerem przy zmianie
8. Weryfikacja: do 10 minut na `Running`, przy porażce błąd ze ścieżkami logów
9. Logowanie, raport FileVault, grupa SSH, `pmset`, opcjonalny zaszyfrowany wolumin, podsumowanie

### Instancje

```yaml
vmhost_instances:
  - name: paas
    cpus: 4
    memory_gib: 8
    disk_gib: 100              # tylko powiększanie
    network: bridged           # bridged | portforward
    mac_address: "52:55:55:a1:b2:c3"
    ssh_port: 60022            # SSH Lima na 127.0.0.1 Maca
    paas: dokploy              # dokploy | coolify | none
    shares:
      - { host_path: /Users/Shared/vmdata, guest_path: /mnt/vmdata, writable: true }
    # forward_ports: [{ guestPort: 8080, hostPort: 8080, proto: tcp }]   # tylko portforward
    # allow_restart: true
```

Instancja jest tworzona poleceniem `limactl create --name=<nazwa> --vm-type=qemu --cpus=N --memory=N --disk=N --mount-type=9p --ssh-port=N --tty=false`; bez udziałów `--mount-none`, z udziałami `--mount-only=<ścieżka>[:w]` i `--set '.mounts[i].mountPoint = "<guest_path>"'`. Sieć, przekierowania i skrypt startowy gościa trafiają przez `--set` jako JSON. Te same flagi służą do `limactl edit`.

Zmiana sieci, udziałów, CPU, RAM albo dysku istniejącej VM wymaga jej zatrzymania. Domyślnie (`vmhost_allow_restart: false`) rola tylko raportuje różnice. Z `allow_restart: true`: `launchctl bootout` (host agent dostaje SIGTERM i zamyka gościa, `ExitTimeOut` 180 s), oczekiwanie na `Stopped`, `limactl edit`, ponowne załadowanie usługi.

### LaunchDaemon i wrapper

- `UserName` = konto serwisowe, `EnvironmentVariables` HOME/USER/LOGNAME/PATH, `WorkingDirectory` = katalog domowy konta, `RunAtLoad`, `KeepAlive {SuccessfulExit: false}`, `ThrottleInterval 30`, `ExitTimeOut 180`, log `~vmsvc/Library/Logs/lima-<nazwa>.log`
- `ProgramArguments` uruchamia `/usr/local/libexec/boxstarter/lima-start` (root:wheel, 0755). Wrapper czeka (z limitem i logiem) na wszystkie ścieżki udziałów, a dla ścieżek pod `/Volumes` na zamontowanie woluminu, potem `exec limactl start --foreground --tty=false <nazwa>`. Bez tego VM startująca przed podłączeniem dysku zewnętrznego kończy się błędem montowania. Po przekroczeniu limitu wrapper kończy się kodem 75 i launchd ponawia start co 30 s
- `limactl stop` kończy host agenta kodem 0, więc launchd go nie wznawia: ręczne zatrzymanie jest respektowane. Ponowny przebieg roli uruchamia zatrzymaną VM (`launchctl kickstart`)
- `community.general.launchd` nie jest używany: steruje przestarzałymi `launchctl load/unload`, a tu potrzebne są `bootstrap`/`bootout`/`print` w domenie `system`

## Dostęp VM do danych

### Typ montowania: 9p

Dla QEMU są dwie opcje: `9p` (virtio-9p w QEMU, domyślne od Lima 1.0) i `reverse-sshfs` (SFTP przez połączenie SSH host agenta). `virtiofs` działa tylko z `vmType: vz`. Wybór: **9p**, bo działa w jądrze gościa (Ubuntu ma `CONFIG_NET_9P_VIRTIO`), nie zależy od sesji SSH (przy reverse-sshfs udział znika, gdy połączenie SSH padnie) i nie wymaga dodatkowych procesów. Wydajność: oba są wyraźnie wolniejsze od dysku VM i od virtiofs, szczególnie przy wielu małych plikach i operacjach na metadanych; do sekwencyjnego czytania i zapisu dużych plików (dane masowe, backupy) wystarczają. Lima nie publikuje liczb dla 9p; jeśli wydajność ma znaczenie, zmierz `fio` w gościu na własnym sprzęcie.

Lima domyślnie używa `securityModel: none`: pliki tworzone z gościa powstają na Macu jako konto serwisowe, a `chown` z gościa jest ignorowany.

### Dysk wewnętrzny

- Katalogi poza katalogami domowymi, np. `/Users/Shared/vmdata` albo osobny wolumin APFS. Nigdy `~/Documents`, `~/Desktop` ani iCloud: chroni je TCC, a proces z LaunchDaemonu nie dostanie zgody. Rola odrzuca ścieżki w `/Users/<konto>` (poza `/Users/Shared`) i iCloud
- Katalog: właściciel administrator, grupa `vmshare`, `2770` i dziedziczony ACL `group:vmshare allow ... file_inherit,directory_inherit` (`chmod +a`). Pliki tworzone przez VM (jako `vmsvc`) są dostępne dla administratora i odwrotnie, niezależnie od umask. ACL działa tylko na nowych plikach; istniejące trzeba poprawić ręcznie (`chmod -R +a ...`)
- W gościu grupa `vmshare` ma ten sam GID (`vmhost_share_group_gid`, domyślnie 3001), a użytkownik gościa do niej należy, bo gość sprawdza bity uprawnień po swojej stronie i nie widzi ACL Maca. Kontenery działające jako root w gościu omijają sprawdzanie w gościu, a po stronie Maca decyduje ACL

### Dysk zewnętrzny

Wolumin musi się zamontować przy starcie bez logowania. Kompromis:

- **Bez szyfrowania**: montuje się sam przy starcie, VM startuje bez udziału człowieka. Dane na dysku są czytelne dla każdego, kto go fizycznie odłączy
- **Zaszyfrowany APFS**: macOS nie odblokuje go bez hasła (hasło w pęku kluczy użytkownika jest niedostępne bez logowania). Po każdym restarcie: `ssh admin@mac`, `diskutil apfs unlockVolume <identyfikator> -stdinpassphrase`; wrapper czeka `vmhost_mount_wait_timeout`, potem launchd ponawia start co 30 s, aż wolumin się pojawi

macOS domyślnie ignoruje własność plików na woluminach zewnętrznych (`GlobalPermissionsEnabled: false` w `diskutil info`): każdy plik wygląda na należący do bieżącego użytkownika, bity uprawnień i ACL nie mają znaczenia. Dla VM to oznacza, że `vmsvc` może wszystko, ale kontrola dostępu przez grupę `vmshare` nie działa. Rola zgłasza ten stan; `vmhost_external_enable_ownership: true` wykonuje `diskutil enableOwnership` (ustawienie trwałe, zapisane w `/var/db/volinfo.database`) i dopiero wtedy ustawia `2770` + ACL. exFAT i FAT nie mają uprawnień ani ACL: rola wtedy nie zmienia katalogu.

### Bazy danych i wolumeny Dockera

Zostają na dysku VM (`disk_gib`), nie na 9p ani sshfs: blokady plików i `fsync` przez 9p nie dają gwarancji, których oczekują bazy, `chown` z gościa jest ignorowany (Postgres i inne obrazy ustawiają właściciela katalogu danych), a wydajność losowego I/O jest niska. Udziały hosta służą do danych masowych i backupów (zrzuty baz z VM na udział).

Alternatywa: **dodatkowy dysk Lima** (`limactl disk create <nazwa> --size 200GiB`, w instancji `additionalDisks: [{name: <nazwa>}]`). To blokowe urządzenie dla gościa (ext4 w gościu, pełna semantyka POSIX, dobra wydajność) niezależne od instancji: przetrwa jej usunięcie. Plik dysku leży zawsze w `$LIMA_HOME/_disks/<nazwa>/` konta serwisowego; Lima nie ma opcji wskazania innej ścieżki. Umieszczenie go na dysku zewnętrznym wymagałoby dowiązania symbolicznego katalogu `_disks/<nazwa>`, czego dokumentacja nie opisuje: do sprawdzenia testem przed użyciem. Rola nie zarządza jeszcze dodatkowymi dyskami.

### TCC a dysk zewnętrzny (do weryfikacji testem)

Niepotwierdzone, czy prywatność TCC (woluminy wymienne, Pełny dostęp do dysku) blokuje procesowi z LaunchDaemonu z `UserName` dostęp do `/Volumes/...`. Demony nie mogą wyświetlić prośby o zgodę, więc ewentualna odmowa będzie cicha. Test:

1. Udział z dysku zewnętrznego w instancji, restart Maca, bez logowania w GUI
2. W gościu: `ls /mnt/<udział>` i zapis pliku; na Macu: `sudo grep -i 'denied\|not permitted' ~vmsvc/.lima/<nazwa>/ha.stderr.log`; `log show --last 10m --predicate 'subsystem == "com.apple.TCC"'`
3. Jeśli jest blokada, Pełny dostęp do dysku (Ustawienia systemowe > Prywatność i ochrona) nadaje się plikowi wykonywalnemu, który TCC uzna za odpowiedzialny: kandydaci to `qemu-system-aarch64` (otwiera pliki 9p) i `limactl` (proces główny zadania launchd po `exec`), w ścieżkach rzeczywistych `/opt/homebrew/Cellar/<formuła>/<wersja>/bin/...`, które zmieniają się po `brew upgrade`. Nie nadawaj go `/bin/sh`. Wynik testu dopisz tutaj

## Sieć: dostęp z LAN i Wi-Fi

### bridged (domyślny)

- `socket_vmnet` budowany ze źródeł z przypiętej wersji (`vmhost_socket_vmnet_version`, v1.2.2) do `/opt/socket_vmnet` (root:wheel, żaden katalog nadrzędny niezapisywalny przez użytkownika). Wersji z Homebrew `limactl sudoers` nie akceptuje
- `~vmsvc/.lima/_config/networks.yaml` z szablonu: `bridged` na wykrytym interfejsie Ethernet, `group: limanet` (Lima domyślnie daje `admin`, do której konto serwisowe nie należy)
- `/private/etc/sudoers.d/lima` z wyjścia `limactl sudoers` uruchomionego jako konto serwisowe (Lima odmawia generowania jako root), instalowany z `visudo -cf`. Reguły przypinają `socket_vmnet` po sha256, więc po przebudowie socket_vmnet rola generuje je ponownie
- Lima wywołuje `sudo --non-interactive` z regułami NOPASSWD, więc start z LaunchDaemonu (bez TTY) powinien działać; potwierdź testem restartu
- VM dostaje adres z DHCP routera. Stały `mac_address` (lokalnie administrowany, np. `52:55:55:xx:xx:xx`) pozwala zarezerwować adres w routerze; bez rezerwacji adres może się zmienić i inventory `paas-vm` przestanie pasować

### portforward (zapasowy)

`portForwards` z `hostIP: 0.0.0.0` dla portów PaaS (Dokploy: 80, 443/tcp, 443/udp, 3000; Coolify: 80, 443, 8000, 6001, 6002). Wady:

- serwisy w VM widzą adres Lima zamiast adresu klienta (logi, limity, listy dostępu)
- cały ruch przechodzi przez proces `limactl` (host agent) i tunel gRPC: większe opóźnienie, niższa przepustowość, restart host agenta zrywa połączenia
- zapora aplikacji macOS musi wpuścić rzeczywistą ścieżkę `limactl`, która zmienia się po `brew upgrade`; wyjątek zgłasza `firewall_exceptions_vmhost` (docs/conventions.md)
- tylko jedna instancja w tym trybie (porty 80/443 Maca)

### Porty

| PaaS | Porty | Uwagi |
|---|---|---|
| Dokploy | 80, 443 (tcp i udp dla HTTP/3), 3000 (panel) | 3000 można wyłączyć w panelu po ustawieniu domeny z HTTPS |
| Coolify | 80, 443, 8000 (panel), 6001 (realtime), 6002 (terminal) | 8000, 6001, 6002 można zamknąć po wystawieniu panelu pod domeną |

### Klienci Wi-Fi

- Telefon czy laptop w Wi-Fi musi być w tej samej sieci (podsieci) co Ethernet Maca. Sieć gościnna zwykle jest osobną podsiecią i ma włączoną izolację klientów: urządzenia z niej nie zobaczą VM
- Izolacja klientów (AP isolation) w zwykłej sieci Wi-Fi też blokuje ruch między urządzeniami; wyłącz ją dla sieci domowej
- Nazwy: lokalny DNS (router, Pi-hole, AdGuard Home) z rekordem wildcard `*.lab.example.pl -> IP VM`, albo sslip.io (`app.192-168-1-50.sslip.io` rozwiązuje się na `192.168.1.50`; wymaga dostępu do internetu i serwerów DNS, które nie filtrują odpowiedzi z adresami prywatnymi)

### TLS w sieci lokalnej

Let's Encrypt HTTP-01 nie zadziała bez publicznego dostępu do portu 80. Opcje:

- **DNS-01**: Traefik (Dokploy i Coolify go używają) z dostawcą DNS, który ma API (np. Cloudflare), wystawia certyfikaty, także wildcard, dla domeny, której rekordy wskazują adres prywatny. Token API w Vault/w panelu PaaS z minimalnym zakresem (tylko edycja strefy)
- **Własny CA** (np. step-ca albo mkcert): certyfikat CA trzeba zainstalować na każdym kliencie, łącznie z telefonami

### Do sprawdzenia testem

- Prywatność sieci lokalnej macOS: demony launchd są według Apple z zasady z niej zwolnione, ale zgłaszano wyjątki; tu demon działa jako `vmsvc`, nie root. W trybie bridged ruch gościa idzie przez vmnet na warstwie 2 i nie przechodzi przez gniazda procesów Maca, więc nie powinien podlegać ani tej funkcji, ani zaporze aplikacji. W trybie portforward połączenia przyjmuje `limactl`, więc zapora aplikacji go dotyczy
- Test: z telefonu w Wi-Fi otwórz panel; przy włączonej zaporze z trybem ukrycia i bez wyjątków porównaj bridged i portforward

## PaaS w VM

Rola `paas_guest` instaluje Dokploy albo Coolify (`paas` w instancji; nigdy oba naraz, bo konkurują o 80/443) oficjalnym skryptem projektu: pobranie do pliku (`get_url`), uruchomienie z `creates`. Oba skrypty same instalują Dockera. Projekty nie publikują sum kontrolnych instalatorów; zmienne `paas_guest_*_installer_checksum` pozwalają przypiąć przejrzaną kopię.

| | Dokploy | Coolify |
|---|---|---|
| Minimum wg dokumentacji | 2 GB RAM, 30 GB dysku | 2 rdzenie, 2 GB RAM, 10 GB dysku |
| arm64 | nie wymienione w dokumentacji (sprawdź testem) | tak |
| Panel | `http://<IP VM>:3000` | `http://<IP VM>:8000` |
| Pierwsze logowanie | pierwsza osoba w panelu tworzy konto administratora | rejestracja administratora w oknie 10 minut po starcie albo konto z `ROOT_USER_*` |

Ansible łączy się z VM po SSH jako użytkownik gościa (nazwa jak konto serwisowe) kluczem z `vmhost_guest_authorized_keys`, który skrypt startowy gościa dopisuje przy każdym starcie. W trybie bridged bezpośrednio na IP VM; w portforward przez `ProxyJump` na Maca i stały `ssh_port` na `127.0.0.1` (przykład w `inventory/host_vars/paas-vm/main.yml`). Po odtworzeniu VM zmienia się klucz hosta: usuń wpis z `~/.ssh/known_hosts`.

Zakładaj konto administratora od razu po instalacji: do tego czasu panel jest otwarty dla każdego w sieci lokalnej.

## Testy do wykonania

Po pierwszym pełnym przebiegu (wynik zapisz tutaj):

- [ ] Drugi przebieg: `changed=0`; `--check --diff` bez błędów
- [ ] Restart z FileVault: `sudo shutdown -r now`, potem `ssh admin@macmini` z innego komputera odblokowuje dysk, po chwili VM osiąga `Running`, panel odpowiada
- [ ] Odcięcie zasilania: Mac wstaje sam (`autorestart 1`), dalej jak wyżej; w gościu `sudo journalctl -b -1 -p warning` po nieczystym zamknięciu
- [ ] Start z odłączonym dyskiem zewnętrznym: w `lima-<nazwa>.log` widać oczekiwanie wrappera i ponowienia co 30 s; po podłączeniu VM startuje sama
- [ ] Telefon w Wi-Fi: panel i usługa wystawiona przez PaaS dostępne po IP i po nazwie z lokalnego DNS
- [ ] Czyste zamykanie gościa przy wyłączaniu hosta: `sudo shutdown -h now`, po starcie w gościu `journalctl -b -1 | tail -50` pokazuje normalne zamknięcie systemd. Niepotwierdzone, czy macOS przy wyłączaniu czeka na demony do `ExitTimeOut` (180 s) i czy host agent Lima zdąży zamknąć gościa
- [ ] TCC i dysk zewnętrzny (sekcja wyżej)
- [ ] Prywatność sieci lokalnej i zapora aplikacji przy bridged i portforward

## Diagnostyka

```bash
sudo -u vmsvc -H /opt/homebrew/bin/limactl list                      # stan VM
sudo -u vmsvc -H /opt/homebrew/bin/limactl shell --workdir=/ paas    # powłoka w gościu
sudo launchctl print system/local.lima.paas                          # stan usługi
sudo launchctl kickstart -k system/local.lima.paas                   # restart VM
sudo tail -f ~vmsvc/Library/Logs/lima-paas.log ~vmsvc/.lima/paas/ha.stderr.log
sudo ls ~vmsvc/.lima/_networks/                                      # logi socket_vmnet
```

`ha.stderr.log` to log host agenta Lima (w trybie `--foreground` bez terminala Lima przekierowuje tam wyjście); `lima-<nazwa>.log` zawiera wrapper i błędy sprzed startu Lima.

## Wymagania jakościowe

- `ansible-lint` w profilu `production` bez błędów, `yamllint`, `shellcheck bootstrap.sh`
- Moduły `ansible.builtin` i `community.general`; `command` tylko tam, gdzie nie ma modułu, z `changed_when`/`failed_when`
- Sekrety tylko w Vault, `no_log` przy hasłach
