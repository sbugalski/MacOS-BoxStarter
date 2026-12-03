# Rola paas_guest

Instaluje w maszynie wirtualnej Dokploy albo Coolify oficjalnym skryptem projektu. Działa wewnątrz gościa (Ubuntu), łącząc się po SSH kluczem administratora dodanym przez rolę `vmhost`.

## Zachowanie

1. Asercje: `paas_guest_paas` to `dokploy`, `coolify` albo `none`; gość to Ubuntu
2. Konflikt: rola kończy się błędem, jeśli w VM jest już drugi PaaS (`/etc/dokploy`, `/data/coolify/source`), bo oba zajmują 80 i 443
3. Zasoby: RAM, vCPU i wolne miejsce na `/` wobec minimów z dokumentacji projektów
4. Instalator pobierany `get_url` do `/opt/boxstarter/paas` (0700, root). Projekty nie publikują sum kontrolnych; `paas_guest_*_installer_checksum` pozwala przypiąć przejrzaną kopię
5. Uruchomienie z `creates` na własnym znaczniku tworzonym dopiero po udanej instalacji, więc nieudana instalacja jest ponawiana, a udana nie
6. Czekanie na panel (`uri` na 127.0.0.1) i instrukcja pierwszego logowania

Oba skrypty same instalują Dockera (get.docker.com). Dokploy inicjuje Docker Swarm z `ADVERTISE_ADDR`: rola podaje adres trasy domyślnej, bo gość Lima ma też interfejs NAT 192.168.5.x, który wykrywanie skryptu mogłoby wybrać.

## Zmienne

| Zmienna | Domyślnie | Opis |
|---|---|---|
| `paas_guest_paas` | `none` | W inventory pobierana z `vmhost_instances[].paas` |
| `paas_guest_dokploy_version` | `""` | Przypięta wersja Dokploy (`DOKPLOY_VERSION`) |
| `paas_guest_dokploy_swarm_init_args` | `""` | Np. `--default-addr-pool 172.20.0.0/16`, gdy LAN używa 10.0.0.0/8 |
| `paas_guest_coolify_root_*` | `""` | Konto administratora tworzone przez instalator; hasło tylko z Vault |
| `paas_guest_coolify_address_pool_base` | `""` | Pula adresów Dockera dla Coolify |
| `paas_guest_coolify_autoupdate` | `true` | Automatyczne aktualizacje Coolify |
| `paas_guest_advertise_addr` | adres trasy domyślnej | Adres ogłaszany przez Dokploy |
| `paas_guest_panel_host` | jak wyżej | Adres panelu w podsumowaniu (przy portforward: adres Maca) |

Aktualizacje PaaS robią same projekty (Coolify: auto-update; Dokploy: z panelu albo `install.sh update`). Rola tylko instaluje.
