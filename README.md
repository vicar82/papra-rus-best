# Papra с русским OCR (tessdata_best + DPI fix)

Кастомный образ Papra с улучшенным распознаванием русских сканированных документов.

## Что изменено

1. **DPI fix**: извлечённые из PDF изображения сохраняются с метаданными **300 dpi**, а рендеринг страниц увеличен с `scale: 2` до `scale: 4`. Tesseract больше не будет получать `Invalid resolution 25 dpi`.
2. **tessdata_best**: вместо стандартной `fast`-модели используется `rus.traineddata` из репозитория `tessdata_best`.
3. **Tesseract CLI**: в образ установлен системный Tesseract с поддержкой русского языка.

## Структура

```
papra-rus-best/
├── Dockerfile              # Сборка кастомного образа
├── docker-compose.yml      # Compose для TrueNAS Scale / обычного Docker
├── patches/
│   └── dpi-fix.patch       # Патч исходников Papra
├── .env.example            # Пример переменных окружения
└── README.md               # Этот файл
```

## Требования

- Docker + Docker Compose
- Для TrueNAS Scale ElectricEel (24.10+): доступ к Shell или Docker Compose App
- ~4–6 GB свободного места для сборки образа

## Публикация на GitHub и автосборка образа

В проекте уже настроен GitHub Actions workflow (`.github/workflows/docker-build.yml`), который автоматически собирает Docker-образ и публикует его в **GitHub Container Registry (ghcr.io)**.

### 1. Создай репозиторий на GitHub

Есть два способа: вручную или через готовый скрипт.

#### Способ А: через скрипт `push-to-github.sh` (быстрее)

1. Создай пустой репозиторий на https://github.com/new (без README и .gitignore).
2. Сгенерируй Personal Access Token на https://github.com/settings/tokens/new со scopes:
   - `repo`
   - `write:packages`
   - `read:packages`
   - `workflow`
3. Запусти скрипт:
   ```bash
   cd /mnt/blue/old_config/papra-rus-best
   ./push-to-github.sh
   ```
   Скрипт спросит логин, имя репозитория и токен, после чего сам запушит код.

#### Способ Б: вручную

```bash
# Внутри папки проекта
git init
git add .
git commit -m "Initial commit: Papra with Russian OCR and DPI fix"

# Создай пустой репозиторий на https://github.com/new (без README и .gitignore)
# Замени <your-github-username> на свой логин
git remote add origin https://github.com/<your-github-username>/papra-rus-best.git
git branch -M main
git push -u origin main
```

### 2. Разреши публикацию пакетов

После первого push:
1. Открой репозиторий на GitHub.
2. Перейди в **Settings → Actions → General → Workflow permissions**.
3. Выбери **Read and write permissions** и отметь **Allow GitHub Actions to create and approve pull requests** (опционально).
4. Или проще: после первого запуска workflow зайди в **Packages and registries** и сделай пакет публичным.

### 3. Автосборка

При каждом `git push` в `main` GitHub Actions соберёт образ и опубликует его как:

```
ghcr.io/<your-github-username>/papra-rus-best:latest
```

При создании тега `v1.0.0` образ будет также доступен как:

```
ghcr.io/<your-github-username>/papra-rus-best:v1.0.0
```

### 4. Использование готового образа

После успешной сборки отредактируй `docker-compose.yml`:

```yaml
services:
  papra:
    container_name: papra-rus-best
    image: ghcr.io/<your-github-username>/papra-rus-best:latest
    # build:
    #   context: .
    #   dockerfile: Dockerfile
    #   args:
    #     PAPRA_VERSION: main
    restart: unless-stopped
    ports:
      - "1221:1221"
    environment:
      - AUTH_SECRET=${AUTH_SECRET:?AUTH_SECRET is required}
      - DOCUMENTS_OCR_LANGUAGES=rus
      - DOCUMENTS_CONTENT_EXTRACTION_ENABLED=true
    volumes:
      - ./app-data:/app/app-data
    user: "${UID:-1000}:${GID:-1000}"
```

И запусти без локальной сборки:

```bash
docker compose pull
docker compose up -d
```

## Быстрый старт (не на TrueNAS)

```bash
cp .env.example .env
# Отредактируй .env, задай AUTH_SECRET

mkdir -p app-data
UID=$(id -u) GID=$(id -g) docker compose up -d --build
```

## Развёртывание на TrueNAS Scale ElectricEel

### Вариант A: через Shell (надёжнее)

1. Скопируйте эту папку на пул TrueNAS, например:
   ```
   /mnt/tank/apps/papra-rus-best/
   ```

2. Создайте директорию для данных:
   ```bash
   mkdir -p /mnt/tank/apps/papra-rus-best/app-data
   ```

3. Создайте файл `.env`:
   ```bash
   cd /mnt/tank/apps/papra-rus-best
   cp .env.example .env
   nano .env
   ```
   Задайте `AUTH_SECRET` (96 hex-символов).

4. В `docker-compose.yml` замените volume на путь в вашем пуле:
   ```yaml
   volumes:
     - /mnt/tank/apps/papra-rus-best/app-data:/app/app-data
   ```

5. Соберите и запустите:
   ```bash
   cd /mnt/tank/apps/papra-rus-best
   docker compose up -d --build
   ```

   Сборка может занять 10–30 минут в зависимости от мощности системы.

### Вариант B: через UI Custom App (Docker Compose)

1. В веб-интерфейсе TrueNAS: **Apps → Discover Apps → Custom App**.
2. Выберите тип **Docker Compose**.
3. Вставьте содержимое `docker-compose.yml` (предварительно убрав или закомментировав блок `build` и раскомментировав строку `image`).
4. Чтобы использовать `image`, сначала соберите образ на другой машине:
   ```bash
   docker build -t papra-rus-best:latest .
   docker save papra-rus-best:latest | gzip > papra-rus-best.tar.gz
   ```
   Затем перенесите на TrueNAS и загрузите:
   ```bash
   docker load < papra-rus-best.tar.gz
   ```
5. Укажите volume `/mnt/tank/apps/papra-rus-best/app-data:/app/app-data`.
6. Задайте переменную окружения `AUTH_SECRET`.

## Проверка

После запуска проверьте, что Tesseract видит русский язык:

```bash
docker exec -it papra-rus-best tesseract --list-langs
```

Должно быть среди прочего:
```
rus
```

Загрузите русский сканированный PDF и посмотрите логи:

```bash
docker logs -f papra-rus-best
```

Вы НЕ должны больше видеть:
```
Warning: Invalid resolution 25 dpi. Using 70 instead.
```

## Обновление

Чтобы обновить Papra до новой версии:

1. Измените `PAPRA_VERSION` в `docker-compose.yml` или `Dockerfile` на нужный тег.
2. Пересоберите:
   ```bash
   docker compose down
   docker compose up -d --build
   ```

## Если сборка не идёт на TrueNAS

Сборка Node.js приложения на TrueNAS может быть медленной или не хватать места. **Рекомендованный путь** — использовать готовый образ из GitHub Container Registry, как описано в разделе [Публикация на GitHub](#публикация-на-github-и-автосборка-образа).

Если по какой-то причине хочется использовать локально собранный образ:

1. Соберите образ на обычном ПК/сервере:
   ```bash
   docker build -t papra-rus-best:latest .
   docker save papra-rus-best:latest | gzip > papra-rus-best.tar.gz
   ```
2. Перенесите `papra-rus-best.tar.gz` на TrueNAS.
3. Загрузите образ:
   ```bash
   docker load < papra-rus-best.tar.gz
   ```
4. В `docker-compose.yml` закомментируйте блок `build` и используйте:
   ```yaml
   image: papra-rus-best:latest
   ```

## Возврат к оригиналу

Если что-то пойдёт не так:

```bash
docker compose down
```

И используйте оригинальный образ Papra:
```yaml
image: ghcr.io/papra-hq/papra:latest
```

## Лицензия

Патч распространяется на тех же условиях, что и Papra. Исходный код Papra: https://github.com/papra-hq/papra
