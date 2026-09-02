import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/gemini_ocr.dart';
import '../services/ocr_provider.dart';
import '../services/qwen_ocr.dart';
import '../services/settings.dart';
import '../services/sync_engine.dart';
import '../services/telegram_sync.dart';

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key, required this.settings, required this.engine});

  final Settings settings;
  final SyncEngine engine;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  late final TextEditingController _gemini =
      TextEditingController(text: widget.settings.geminiKey);
  late final TextEditingController _qwen =
      TextEditingController(text: widget.settings.qwenKey);
  late final TextEditingController _qwenModel =
      TextEditingController(text: widget.settings.qwenModel);
  late OcrEngine _engine = widget.settings.engine;
  late final TextEditingController _sheetId =
      TextEditingController(text: widget.settings.sheetId);
  late final TextEditingController _sheetName =
      TextEditingController(text: widget.settings.sheetName);
  late final TextEditingController _sa =
      TextEditingController(text: widget.settings.serviceAccountJson);
  late final TextEditingController _tgToken =
      TextEditingController(text: widget.settings.telegramToken);
  late final TextEditingController _tgChat =
      TextEditingController(text: widget.settings.telegramChatId);
  late bool _tgEnabled = widget.settings.telegramEnabled;

  @override
  void initState() {
    super.initState();
    widget.engine.addListener(_onEngine);
  }

  @override
  void dispose() {
    widget.engine.removeListener(_onEngine);
    _gemini.dispose();
    _qwen.dispose();
    _qwenModel.dispose();
    _sheetId.dispose();
    _sheetName.dispose();
    _sa.dispose();
    _tgToken.dispose();
    _tgChat.dispose();
    super.dispose();
  }

  void _onEngine() => setState(() {});

  Future<void> _save() async {
    await widget.settings.save(
      geminiKey: _gemini.text,
      qwenKey: _qwen.text,
      qwenModel: _qwenModel.text,
      engine: _engine,
      sheetId: _sheetId.text,
      sheetName: _sheetName.text,
      serviceAccountJson: _sa.text,
      telegramEnabled: _tgEnabled,
      telegramToken: _tgToken.text,
      telegramChatId: _tgChat.text,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Сохранено')),
    );
  }

  /// Проверяем ровно то, что сейчас введено в полях, — без сохранения.
  Future<void> _testOcr() async {
    final provider = switch (_engine) {
      OcrEngine.gemini => GeminiOcr(_gemini.text.trim()),
      OcrEngine.qwen =>
        QwenOcr(_qwen.text.trim(), model: _qwenModel.text.trim()),
    };
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(child: Text('Проверяем связь с ${provider.label}...')),
          ],
        ),
      ),
    );
    final report = await provider.selfTest();
    if (!mounted) return;
    Navigator.of(context).pop();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Проверка ${provider.label}'),
        content: SingleChildScrollView(
          child: SelectableText(report, style: const TextStyle(fontSize: 13)),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: report));
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Скопировать'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
  }

  /// Проверяем то, что введено в полях сейчас, — без сохранения.
  /// В канал уйдёт пробное сообщение: иначе право на публикацию не проверить.
  Future<void> _testTelegram() async {
    final tg = TelegramSync.parse(
      botToken: _tgToken.text,
      chatIdsRaw: _tgChat.text,
    );
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Expanded(child: Text('Проверяем связь с Telegram...')),
          ],
        ),
      ),
    );
    String report;
    try {
      report = await tg.selfTest();
    } catch (e) {
      report = 'Ошибка: $e';
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Проверка Telegram'),
        content: SingleChildScrollView(
          child: SelectableText(report, style: const TextStyle(fontSize: 13)),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: report));
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Скопировать'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.engine;
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Статус синхронизации',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(e.status),
                  if (e.lastError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: SelectableText(e.lastError!,
                          style: const TextStyle(color: Colors.red)),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    'Распознано за сессию: ${e.ocrSuccess}   •   '
                    'Ошибок: ${e.ocrFailed}   •   В таблицу: ${e.uploaded}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const Divider(height: 20),
                  Row(
                    children: [
                      const Icon(Icons.send, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Telegram: ${e.tgStatus}',
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                  if (e.tgError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: SelectableText(e.tgError!,
                          style: const TextStyle(color: Colors.red)),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Отправлено в канал за сессию: ${e.tgSent}'
                      '${e.tgPending > 0 ? '   •   в очереди: ${e.tgPending}' : ''}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: e.running ? null : () => e.runOnce(),
                        icon: const Icon(Icons.sync),
                        label: const Text('Запустить синхронизацию'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _testOcr,
                        icon: const Icon(Icons.wifi_tethering),
                        label: Text('Проверить ${_engine.title}'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _testTelegram,
                        icon: const Icon(Icons.send_outlined),
                        label: const Text('Проверить Telegram'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const _HelpSection(),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Чем распознавать фото',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  const Text(
                    'Нужен ключ только того сервиса, который выбран.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 8),
                  RadioGroup<OcrEngine>(
                    groupValue: _engine,
                    onChanged: (v) {
                      if (v != null) setState(() => _engine = v);
                    },
                    child: Column(
                      children: [
                        for (final e in OcrEngine.values)
                          RadioListTile<OcrEngine>(
                            value: e,
                            contentPadding: EdgeInsets.zero,
                            title: Text(e.title),
                            subtitle: Text(
                              e.hint,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (_engine == OcrEngine.qwen) ...[
                    TextField(
                      controller: _qwen,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Qwen API key',
                        helperText: 'Alibaba Cloud Model Studio → API-ключ',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _qwenModel,
                      decoration: const InputDecoration(
                        labelText: 'Модель Qwen (необязательно)',
                        helperText: 'Пусто — выбрать самую свежую автоматически',
                        hintText: 'qwen-vl-max-latest',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ] else
                    TextField(
                      controller: _gemini,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Gemini API key',
                        border: OutlineInputBorder(),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _sheetId,
            decoration: const InputDecoration(
              labelText: 'Google Sheets ID',
              hintText: '1AbC...xyz',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _sheetName,
            decoration: const InputDecoration(
              labelText: 'Имя листа',
              hintText: 'Sheet1',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _sa,
            maxLines: 8,
            decoration: const InputDecoration(
              labelText: 'Service account JSON',
              hintText: '{"type":"service_account",...}',
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Канал в Telegram',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  const Text(
                    'Показания вместе с фото будут публиковаться в канале. '
                    'Читателей добавляйте в самом Telegram — в приложении '
                    'для этого ничего менять не нужно.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _tgEnabled,
                    onChanged: (v) => setState(() => _tgEnabled = v),
                    title: const Text('Отправлять в Telegram'),
                  ),
                  TextField(
                    controller: _tgToken,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Токен бота',
                      helperText: 'От @BotFather, вида 123456789:AA...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _tgChat,
                    decoration: const InputDecoration(
                      labelText: 'ID канала',
                      hintText: '-1001234567890',
                      helperText: 'Или @имя_канала. Несколько — через запятую',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('Сохранить'),
          ),
          const SizedBox(height: 24),
          const Text(
            'Колонки в Google Sheets: meter_number, tariff, kwh, reading_date, photo, recognized_at, added_at',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          const Text(
            'Не забудьте поделиться таблицей с email сервисного аккаунта (роль «Редактор»).',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}

class _HelpSection extends StatelessWidget {
  const _HelpSection();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.help_outline),
        title: const Text(
          'Как начать работу — пошаговая инструкция',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          _HelpIntro(),
          SizedBox(height: 12),
          _HelpStep(
            number: '1',
            title: 'Получить ключ для распознавания цифр на фото',
            body:
                'Цифры со снимка считывает сервис искусственного интеллекта. '
                'На выбор два, ключ нужен только от одного:\n\n'
                'Qwen (Alibaba) — работает из России, рекомендуется:\n'
                '• Откройте сайт: https://modelstudio.console.alibabacloud.com\n'
                '• Зарегистрируйтесь и войдите.\n'
                '• Найдите раздел «API keys» и нажмите «Create API key».\n'
                '• Появится длинная строка из букв и цифр — это ключ. '
                'Скопируйте его.\n'
                '• Вставьте в поле «Qwen API key» ниже. Поле «Модель Qwen» '
                'оставьте пустым — приложение само выберет подходящую.\n\n'
                'Gemini (Google) — только если телефон выходит в интернет '
                'не из России:\n'
                '• Откройте: https://aistudio.google.com/app/apikey\n'
                '• Войдите в свой аккаунт Google.\n'
                '• Нажмите «Create API key», скопируйте ключ.\n'
                '• Вставьте в поле «Gemini API key» ниже.\n\n'
                'Выбранный сервис отмечается кружком в блоке «Чем распознавать '
                'фото». Кнопка «Проверить» рядом со статусом сразу покажет, '
                'работает ли ключ с этого телефона.\n\n'
                'Ключ — как пароль. Никому его не показывайте.',
          ),
          _HelpStep(
            number: '2',
            title: 'Создать таблицу Google, куда будут записываться показания',
            body:
                'Все показания счётчиков будут автоматически складываться '
                'в таблицу в Интернете — её можно открыть с любого устройства.\n\n'
                'Что нужно сделать:\n'
                '• Откройте сайт: https://sheets.google.com\n'
                '• Войдите тем же аккаунтом Google.\n'
                '• Нажмите на большой плюс «+» — «Создать пустую таблицу».\n'
                '• Сверху, где написано «Новая таблица», впишите любое '
                'удобное название, например «Счётчики».\n'
                '• Закрывать таблицу не надо — она сохраняется сама.',
          ),
          _HelpStep(
            number: '3',
            title: 'Скопировать ID таблицы',
            body:
                'ID — это код Вашей таблицы. По нему приложение её находит.\n\n'
                'Что нужно сделать:\n'
                '• Посмотрите на адресную строку браузера, когда таблица '
                'открыта. Адрес выглядит примерно так:\n'
                '   https://docs.google.com/spreadsheets/d/'
                '1AbCdEf...XyZ/edit\n'
                '• Та длинная часть между «/d/» и «/edit» — это и есть ID.\n'
                '• Выделите её мышкой (или пальцем на телефоне) и скопируйте.\n'
                '• Вставьте в поле «Google Sheets ID» ниже.',
          ),
          _HelpStep(
            number: '4',
            title: 'Указать имя листа',
            body:
                'У таблицы внизу есть вкладки — «Лист1», «Sheet1» и т. п. '
                'Это и называется именем листа.\n\n'
                '• Если Вы ничего не меняли, обычно стоит «Sheet1» или «Лист1».\n'
                '• Посмотрите на ярлычок снизу таблицы и впишите ровно то же '
                'самое в поле «Имя листа».\n'
                '• Если хотите — можно дважды щёлкнуть по ярлычку и '
                'переименовать лист как удобно (например, «Показания»). '
                'Тогда впишите новое имя сюда.',
          ),
          _HelpStep(
            number: '5',
            title: 'Создать «сервисный аккаунт» (чтобы приложение могло '
                'писать в таблицу)',
            body:
                'Сервисный аккаунт — это специальный «робот-пользователь» '
                'от имени которого приложение будет добавлять строки в '
                'таблицу. Без него ничего не запишется.\n\n'
                'Это самый длинный шаг — делается один раз. Лучше с компьютера.\n\n'
                'Часть А — создаём проект:\n'
                '• Откройте: https://console.cloud.google.com/\n'
                '• Войдите тем же аккаунтом Google.\n'
                '• Сверху слева нажмите на список проектов и выберите '
                '«New Project» (Новый проект). Имя — любое, например '
                '«schetchiki». Нажмите «Create».\n'
                '• Дождитесь, пока проект создастся, и убедитесь, что он '
                'выбран сверху.\n\n'
                'Часть Б — включаем нужный сервис:\n'
                '• В строке поиска сверху наберите: Google Sheets API.\n'
                '• Откройте найденный пункт и нажмите синюю кнопку «Enable» '
                '(Включить).\n\n'
                'Часть В — создаём сам сервисный аккаунт:\n'
                '• В строке поиска наберите: Service Accounts.\n'
                '• Нажмите «Create service account» (Создать сервисный '
                'аккаунт).\n'
                '• Имя — любое, например «schetchiki-bot». Нажмите «Create '
                'and continue», потом «Done».\n\n'
                'Часть Г — скачиваем ключ (файл JSON):\n'
                '• В списке сервисных аккаунтов нажмите на тот, что только '
                'что создали.\n'
                '• Перейдите на вкладку «Keys» (Ключи).\n'
                '• Нажмите «Add key» → «Create new key» → выберите «JSON» → '
                '«Create».\n'
                '• На компьютер скачается небольшой файл с расширением '
                '.json — это и есть ключ.\n'
                '• Откройте этот файл в Блокноте, выделите всё его '
                'содержимое (Ctrl+A) и скопируйте (Ctrl+C).\n'
                '• Вставьте в поле «Service account JSON» ниже.',
          ),
          _HelpStep(
            number: '6',
            title: 'Дать сервисному аккаунту доступ к таблице',
            body:
                'Сейчас «робот» создан, но в Вашу таблицу он ещё не пускают. '
                'Нужно поделиться таблицей с ним — точно так же, как Вы '
                'поделились бы с другом.\n\n'
                '• В файле JSON (или прямо в окне сервисного аккаунта) '
                'найдите строку «client_email». Это адрес вида '
                'что-то@что-то.iam.gserviceaccount.com — скопируйте его.\n'
                '• Откройте Вашу таблицу Google.\n'
                '• Справа сверху нажмите зелёную кнопку «Поделиться» '
                '(Share).\n'
                '• Вставьте этот адрес в поле для email.\n'
                '• Справа выберите роль «Редактор» (Editor).\n'
                '• Нажмите «Отправить» (Send). Если спросит про '
                'уведомление — можно без него.',
          ),
          _HelpStep(
            number: '7',
            title: 'Сохранить настройки и проверить',
            body:
                '• Убедитесь, что заполнено всё: ключ выбранного сервиса '
                '(Qwen или Gemini), ID таблицы, имя листа и JSON сервисного '
                'аккаунта.\n'
                '• Нажмите кнопку «Сохранить» внизу.\n'
                '• Затем нажмите «Запустить синхронизацию» наверху.\n'
                '• Если в строке «Статус синхронизации» появится сообщение '
                'об успехе — всё работает.\n'
                '• Если красным цветом написана ошибка — проверьте, что '
                'поделились таблицей с сервисным аккаунтом (шаг 6) и что '
                'ID таблицы скопирован без лишних пробелов.',
          ),
          _HelpStep(
            number: '8',
            title: 'Настроить канал в Telegram (необязательно)',
            body:
                'Показания вместе с фотографией могут сразу публиковаться '
                'в канале Telegram — удобно, если результат должны видеть '
                'несколько человек. Читателей Вы добавляете сами, вручную, '
                'прямо в Telegram.\n\n'
                'Часть А — создать бота:\n'
                '• В Telegram найдите @BotFather и напишите ему /newbot.\n'
                '• Он спросит название и имя бота (имя должно '
                'заканчиваться на «bot», например schetchiki_dom_bot).\n'
                '• В ответ он пришлёт токен — длинную строку вида '
                '123456789:AAE... Скопируйте её в поле «Токен бота» ниже.\n'
                '• Токен — как пароль, никому его не пересылайте.\n\n'
                'Часть Б — создать канал и впустить туда бота:\n'
                '• В Telegram нажмите «Создать канал», задайте название, '
                'тип — «Частный».\n'
                '• Откройте канал → «Управление каналом» → '
                '«Администраторы» → «Добавить администратора».\n'
                '• Найдите своего бота по его имени и добавьте. Достаточно '
                'права «Публикация сообщений».\n\n'
                'Часть В — узнать ID канала:\n'
                '• Напишите в канал любое сообщение.\n'
                '• Перешлите это сообщение боту @getidsbot (или '
                '@userinfobot) — он ответит числом вида -1001234567890. '
                'Это и есть ID канала.\n'
                '• Вставьте его в поле «ID канала» ниже.\n\n'
                'Часть Г — включить и проверить:\n'
                '• Включите переключатель «Отправлять в Telegram».\n'
                '• Нажмите «Сохранить», затем «Проверить Telegram» наверху. '
                'В канале должно появиться пробное сообщение.\n'
                '• После включения в канал уйдут не только новые, но и все '
                'ранее сделанные фото с их показаниями — порциями, '
                'чтобы Telegram не ругался на частые сообщения.\n\n'
                'Как добавить читателей:\n'
                '• Откройте канал → «Участники» → «Добавить подписчиков», '
                'либо «Пригласительные ссылки» и отправьте ссылку тому, '
                'кого хотите пустить.\n'
                '• В приложении при этом ничего менять не нужно.',
          ),
          SizedBox(height: 8),
          Text(
            'Эту инструкцию достаточно пройти один раз. Дальше нужно будет '
            'только фотографировать счётчик — всё остальное приложение '
            'делает само.',
            style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }
}

class _HelpIntro extends StatelessWidget {
  const _HelpIntro();

  @override
  Widget build(BuildContext context) {
    return const Text(
      'Перед первым использованием нужно один раз настроить две вещи:\n'
      '  1) ключ для распознавания цифр на фото (Qwen или Gemini);\n'
      '  2) доступ к таблице Google, куда будут записываться показания.\n'
      'По желанию — шаг 8: канал в Telegram, куда показания будут '
      'приходить вместе с фото.\n\n'
      'Ниже подробно по шагам. Не торопитесь — после этого приложение '
      'будет работать само.',
      style: TextStyle(fontSize: 14, height: 1.4),
    );
  }
}

class _HelpStep extends StatelessWidget {
  const _HelpStep({
    required this.number,
    required this.title,
    required this.body,
  });

  final String number;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Colors.green,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  number,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 38, top: 6),
            child: Text(
              body,
              style: const TextStyle(fontSize: 14, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
