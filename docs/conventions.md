# Konwencje repozytorium

## Obszary, playbooki, tagi

- Obszar = jedna rola i jeden playbook w `playbooks/` (`base`, `apps`, `dotfiles`, `vmhost`, `firewall`, `paas`). `playbooks/site.yml` importuje je w ustalonej kolejności
- Każdy playbook obszaru ma tag równy nazwie obszaru na poziomie play, więc `--tags vmhost` działa tak samo z `site.yml`, jak uruchomienie `playbooks/vmhost.yml`
- Nowy obszar: rola w `roles/<obszar>`, playbook z tagiem `<obszar>`, wpis w `site.yml`, grupa w `inventory/hosts.yml`, jeśli obszar nie dotyczy wszystkich Maców

## Role

- Struktura: `defaults/main.yml` (wszystko, co użytkownik może zmienić), `vars/main.yml` (wartości wewnętrzne wyliczane z defaults), `tasks/`, `templates/`, `handlers/`, `meta/main.yml`, `meta/argument_specs.yml`, `README.md`
- `meta/argument_specs.yml` w każdej roli: walidacja typów przy starcie roli i dokumentacja zmiennych
- Wszystkie zmienne roli (defaults, vars, `set_fact`, `register`, `loop_var`) mają prefiks nazwy roli, np. `vmhost_`. Zmienne inventory spoza ról: prefiks grupy (`macs_`), `boxstarter_` dla globalnych, `vault_<rola>_` dla sekretów
- Moduły zawsze przez FQCN (`ansible.builtin.*`, `community.general.*`)
- Nazwy zadań i komunikaty po polsku; szablon Jinja w nazwie tylko na końcu (`"Utwórz instancję: VM {{ vmhost_vm.name }}"`). Komentarze w kodzie po angielsku

## Uprawnienia

- Playbooki mają `become: false`; zadania, które muszą działać jako root, mają `become: true` każde z osobna
- Homebrew zawsze jako jego właściciel (administrator), nigdy jako root
- Polecenia jako konto bez uprawnień (np. konto serwisowe vmhost) uruchamiamy z zadania roota przez `sudo -n -H -u <konto> /usr/bin/env PATH=... HOME=... <polecenie>` (lista `vmhost_as_service_user`), a nie przez `become_user`. Powód: `become_user` na nieuprzywilejowane konto wymaga, żeby to konto mogło czytać pliki tymczasowe Ansible; na macOS Ansible próbuje wtedy `chmod +a`, co zależy od wersji i konfiguracji, a pipelining nie obejmuje modułów kopiujących pliki. Polecenie przez `sudo -u` z roota nie tworzy plików tymczasowych w kontekście konta docelowego, ustawia jawnie PATH (sudo go resetuje, a Lima potrzebuje `qemu-system-aarch64` z Homebrew) i działa identycznie lokalnie i przez SSH. Katalog roboczy `chdir: /private/tmp`, bo konto serwisowe nie ma dostępu do katalogu domowego administratora

## Idempotencja i tryb --check

- Drugi przebieg ma dawać `changed=0`
- Każde `command`/`shell` ma `changed_when` (albo `creates`) i, gdy kod wyjścia niezerowy jest normalny, `failed_when`
- Zadania tylko do odczytu: `changed_when: false`, `check_mode: false`, żeby `--check --diff` widziało prawdziwy stan
- Zadania zależne od czegoś, co powstaje dopiero w tym przebiegu (np. `limactl` przed instalacją), są warunkowane istnieniem zasobu albo `not ansible_check_mode`
- Składnia Go w poleceniach (`{{.Status}}` w `limactl list --format`) jest oznaczona `!unsafe` w `vars/main.yml`, żeby Jinja jej nie interpretowała
- `shell` tylko tam, gdzie potrzebny jest potok albo kilka poleceń w jednym kroku (wtedy `set -o pipefail`, `executable: /bin/bash`)

## Sekrety

- Tylko Ansible Vault: `inventory/group_vars/<grupa>/vault.yml` (zaszyfrowany), zmienne `vault_*`. W repozytorium są wyłącznie wzorce `vault.yml.example`, których Ansible nie wczytuje (nieznane rozszerzenie)
- `no_log: true` przy każdym zadaniu, które dostaje hasło. Hasła nie trafiają do argv, gdy narzędzie przyjmuje stdin (`diskutil -stdinpassphrase`)

## Pakiety Homebrew

Jedyny właściciel: rola `homebrew`.

- Pakiety hosta albo grupy: `homebrew_formulae` / `homebrew_casks` w inventory
- Pakiety wymagane przez rolę: rola woła `include_role: name=homebrew, tasks_from=packages` z `homebrew_packages_formulae` / `homebrew_packages_casks`. Zależność jest zadeklarowana obok kodu, który jej używa, i działa także, gdy uruchamiany jest tylko jeden obszar

## Zapora: jak role zgłaszają wyjątki

Rola `firewall` jest jedynym właścicielem stanu zapory aplikacji macOS: włączenie, tryb ukrycia, blokowanie wszystkiego i lista aplikacji. Żadna inna rola nie wywołuje `socketfilterfw` w trybie zapisu (odczyt do raportów jest dozwolony; `vmhost` pokazuje stan zapory w podsumowaniu).

**Wybrane rozwiązanie: zmienne-listy w inventory, scalane przez rolę firewall.** Każdy obszar, który potrzebuje wyjątku, definiuje w inventory listę `firewall_exceptions_<obszar>`:

```yaml
# inventory/group_vars/vm_hosts/main.yml
firewall_exceptions_vmhost:
  - name: Lima (przekierowanie portów VM)
    program: /opt/homebrew/bin/limactl   # ścieżka lub link; firewall rozwiązuje realpath
    action: allow                        # allow | block
```

Rola `firewall` zbiera wszystkie zmienne pasujące do `^firewall_exceptions_.+` (`query('ansible.builtin.varnames', ...)` + `query('ansible.builtin.vars', ...)`), rozwiązuje ścieżki i stosuje wynik jako całość.

Dlaczego nie `include_role: name=firewall, tasks_from=exception` wołane z innych ról:

- Stan docelowy byłby rozproszony po przebiegach: uruchomienie samego `--tags firewall` nie wiedziałoby o wyjątkach z `vmhost`, więc nie mogłoby usuwać nieaktualnych wpisów bez ryzyka skasowania potrzebnych
- Zmienne w inventory są widoczne w każdym przebiegu niezależnie od tego, które role się wykonują, więc rola firewall zawsze widzi pełną listę i może działać deklaratywnie (dodaj brakujące, usuń zbędne)
- Wyjątek może zależeć od konfiguracji obszaru (np. tylko gdy któraś VM ma `network: portforward`): wyrażenie Jinja w inventory to obsługuje

Konsekwencje: wyjątek definiuje się w inventory obok konfiguracji obszaru, nie w `defaults` roli (domyślne zmienne roli nie są widoczne, gdy ta rola nie jest w przebiegu). Po `brew upgrade` trzeba ponownie uruchomić obszar firewall, bo realpath binariów Homebrew się zmienia.

Ten sam wzorzec (zmienna-lista z sufiksem obszaru, scalana przez właściciela) stosujemy dla każdego innego zasobu globalnego, który dostanie jedną rolę-właściciela.

## Lokalnie i zdalnie

- Lokalnie na Macu: `-e boxstarter_local=true` przełącza `ansible_connection: local` i `ansible_python_interpreter: "{{ ansible_playbook_python }}"` (Python z `uv tool install ansible-core`)
- Zdalnie: SSH jako `macs_admin_user`, interpreter `/usr/bin/python3` (z Command Line Tools)
- `become`: `--ask-become-pass` albo `ansible_become_password` z Vault (`vault_macs_become_password`)
