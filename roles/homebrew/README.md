# Rola homebrew

Jedyne miejsce, które instaluje pakiety Homebrew. Samego Homebrew nie instaluje: robi to `bootstrap.sh`, bo Ansible potrzebuje wcześniej Command Line Tools, które instalator Homebrew dostarcza.

## Jak zgłaszać pakiety

- Pakiety hosta albo grupy: `homebrew_formulae` i `homebrew_casks` w inventory (`group_vars/macs/main.yml`, `host_vars/<host>/main.yml`)
- Pakiety wymagane przez rolę: rola woła punkt wejścia `packages`, więc jej zależności są zadeklarowane obok kodu, który ich używa:

```yaml
- name: Zainstaluj pakiety wymagane przez rolę
  ansible.builtin.include_role:
    name: homebrew
    tasks_from: packages
  vars:
    homebrew_packages_formulae: [lima, qemu]
    homebrew_packages_requester: vmhost
```

Zadania Homebrew zawsze mają `become: false`: Homebrew odmawia pracy jako root, a jego katalog należy do administratora. Rola sprawdza, że Ansible łączy się jako właściciel `{{ homebrew_prefix }}`.

## Zmienne

| Zmienna | Domyślnie | Opis |
|---|---|---|
| `homebrew_prefix` | `/opt/homebrew` | Katalog Homebrew |
| `homebrew_formulae` | `[]` | Formuły z inventory |
| `homebrew_casks` | `[]` | Caski z inventory |
| `homebrew_update` | `false` | `brew update` przed instalacją |

Rola tylko dodaje pakiety (`state: present`). Aktualizacje (`brew upgrade`) zostają ręczne, bo potrafią zmienić ścieżki binariów (np. `limactl`) używane przez inne obszary.
