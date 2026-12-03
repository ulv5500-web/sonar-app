import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

final FlutterLocalNotificationsPlugin notificationsPlugin =
    FlutterLocalNotificationsPlugin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Asia/Riyadh'));

  const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
  const initSettings = InitializationSettings(android: androidSettings);
  await notificationsPlugin.initialize(initSettings);

  await notificationsPlugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();

  runApp(const SonarApp());
}

class SonarApp extends StatelessWidget {
  const SonarApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'سونار أبو عمر',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.indigo,
        useMaterial3: true,
        fontFamily: 'sans-serif',
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: HomeScreen(),
      ),
    );
  }
}

class ClientAppointment {
  String id;
  String name;
  String phone;
  String location;
  String date;
  String time;
  String notes;
  String status;

  ClientAppointment({
    required this.id,
    required this.name,
    required this.phone,
    this.location = '',
    required this.date,
    required this.time,
    this.notes = '',
    this.status = 'قادم',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'location': location,
        'date': date,
        'time': time,
        'notes': notes,
        'status': status,
      };

  factory ClientAppointment.fromJson(Map<String, dynamic> json) =>
      ClientAppointment(
        id: json['id'],
        name: json['name'] ?? '',
        phone: json['phone'] ?? '',
        location: json['location'] ?? '',
        date: json['date'] ?? '',
        time: json['time'] ?? '',
        notes: json['notes'] ?? '',
        status: json['status'] ?? 'قادم',
      );
}

String formatDate(DateTime d) {
  return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
}

String normalizePhone(String raw) {
  String digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('00966')) {
    digits = '966${digits.substring(5)}';
  } else if (digits.startsWith('05')) {
    digits = '966${digits.substring(1)}';
  } else if (digits.startsWith('5') && digits.length == 9) {
    digits = '966$digits';
  }
  return digits;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<ClientAppointment> items = [];
  String searchQuery = '';
  String filterMode = 'الكل';

  int reminderHour = 8;
  int reminderMinute = 0;
  bool reminderEnabled = true;

  String confirmTemplate =
      'السلام عليكم أخوي {name}، معك أبو عمر لفحص السونار.\nنؤكد لك موعدنا يوم {date} الساعة {time}.\nفضلاً أرسل الموقع للتأكيد.';

  String apologyTemplate =
      'السلام عليكم أخوي {name}، معك أبو عمر لفحص السونار.\nنعتذر منك لظرف طارئ عن موعد اليوم، وبإذن الله ننسق معك موعد بديل قريباً.';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('sonar_appointments');
    if (raw != null) {
      final List list = jsonDecode(raw);
      setState(() {
        items = list.map((e) => ClientAppointment.fromJson(e)).toList();
      });
    }
    setState(() {
      confirmTemplate = prefs.getString('confirm_tpl') ?? confirmTemplate;
      apologyTemplate = prefs.getString('apology_tpl') ?? apologyTemplate;
      reminderHour = prefs.getInt('rem_hour') ?? 8;
      reminderMinute = prefs.getInt('rem_min') ?? 0;
      reminderEnabled = prefs.getBool('rem_enabled') ?? true;
    });
    if (reminderEnabled) {
      _scheduleDailyMorningReminder();
    }
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'sonar_appointments',
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _saveTemplatesAndReminder() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('confirm_tpl', confirmTemplate);
    await prefs.setString('apology_tpl', apologyTemplate);
    await prefs.setInt('rem_hour', reminderHour);
    await prefs.setInt('rem_min', reminderMinute);
    await prefs.setBool('rem_enabled', reminderEnabled);
    if (reminderEnabled) {
      await _scheduleDailyMorningReminder();
    } else {
      await notificationsPlugin.cancel(100);
    }
  }

  Future<void> _scheduleDailyMorningReminder() async {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      reminderHour,
      reminderMinute,
    );
    if (scheduled.isBefore(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }

    const androidDetails = AndroidNotificationDetails(
      'daily_sonar_channel',
      'التذكير الصباحي لمواعيد السونار',
      channelDescription: 'تنبيه يومي لإرسال رسائل المواعيد للعملاء',
      importance: Importance.max,
      priority: Priority.high,
    );

    await notificationsPlugin.zonedSchedule(
      100,
      'تذكير مواعيد السونار - أبو عمر',
      'صباح الخير يا أبو عمر، افتح التطبيق لإرسال رسائل التأكيد أو الاعتذار لعملاء اليوم.',
      scheduled,
      const NotificationDetails(android: androidDetails),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  Future<void> _openWhatsApp(ClientAppointment item, String rawTemplate) async {
    final phone = normalizePhone(item.phone);
    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رقم الجوال غير صحيح')),
      );
      return;
    }
    final msg = rawTemplate
        .replaceAll('{name}', item.name)
        .replaceAll('{date}', item.date)
        .replaceAll('{time}', item.time);

    final uri = Uri.parse(
      'https://wa.me/$phone?text=${Uri.encodeComponent(msg)}',
    );

    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح واتساب على الجهاز')),
        );
      }
    }
  }

  Future<void> _openMapLocation(String loc) async {
    if (loc.trim().isEmpty) return;
    Uri uri;
    if (loc.startsWith('http://') || loc.startsWith('https://')) {
      uri = Uri.parse(loc.trim());
    } else {
      uri = Uri.parse(
        'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(loc.trim())}',
      );
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _addOrEditDialog({ClientAppointment? existing}) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final locCtrl = TextEditingController(text: existing?.location ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    DateTime selectedDate = DateTime.now();
    if (existing != null) {
      final p = existing.date.split('/');
      if (p.length == 3) {
        selectedDate = DateTime(
          int.tryParse(p[0]) ?? DateTime.now().year,
          int.tryParse(p[1]) ?? DateTime.now().month,
          int.tryParse(p[2]) ?? DateTime.now().day,
        );
      }
    }

    TimeOfDay selectedTime = const TimeOfDay(hour: 16, minute: 0);
    String formattedTime = existing?.time ?? '4:00 م';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: Text(existing == null ? 'إضافة عميل وموعد جديد' : 'تعديل بيانات الموعد'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم العميل (يسمح بالتكرار)',
                        prefixIcon: Icon(Icons.person),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'رقم الجوال (غير مكرر)',
                        hintText: '05xxxxxxxx',
                        prefixIcon: Icon(Icons.phone),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: locCtrl,
                      decoration: const InputDecoration(
                        labelText: 'موقع العميل أو رابط الخريطة',
                        prefixIcon: Icon(Icons.location_on),
                      ),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: selectedDate,
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) {
                          setDialogState(() => selectedDate = picked);
                        }
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'تاريخ الموعد',
                          suffixIcon: Icon(Icons.calendar_today),
                        ),
                        child: Text(formatDate(selectedDate)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: selectedTime,
                        );
                        if (picked != null) {
                          setDialogState(() {
                            selectedTime = picked;
                            final h = picked.hourOfPeriod == 0 ? 12 : picked.hourOfPeriod;
                            final m = picked.minute.toString().padLeft(2, '0');
                            final period = picked.period == DayPeriod.am ? 'ص' : 'م';
                            formattedTime = '$h:$m $period';
                          });
                        }
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'وقت الموعد',
                          suffixIcon: Icon(Icons.access_time),
                        ),
                        child: Text(formattedTime),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظات (عدد الحلال / نوعه)',
                        prefixIcon: Icon(Icons.note),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء'),
                ),
                ElevatedButton(
                  onPressed: () {
                    final name = nameCtrl.text.trim();
                    final rawPhone = phoneCtrl.text.trim();
                    if (name.isEmpty || rawPhone.isEmpty) return;

                    final norm = normalizePhone(rawPhone);
                    final duplicate = items.where((e) =>
                        normalizePhone(e.phone) == norm &&
                        e.id != existing?.id);

                    if (duplicate.isNotEmpty) {
                      final dupItem = duplicate.first;
                      showDialog(
                        context: context,
                        builder: (warnCtx) => Directionality(
                          textDirection: TextDirection.rtl,
                          child: AlertDialog(
                            title: const Text('تنبيه: الرقم موجود بالتطبيق!'),
                            content: Text(
                              'رقم الجوال ($rawPhone) مسجل مسبقاً في التطبيق باسم:\n\n'
                              'الاسم: ${dupItem.name}\n'
                              'آخر موعد: ${dupItem.date} - ${dupItem.time}\n'
                              'الموقع: ${dupItem.location.isEmpty ? "غير مسجل" : dupItem.location}',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(warnCtx),
                                child: const Text('حسناً'),
                              ),
                              ElevatedButton(
                                onPressed: () {
                                  Navigator.pop(warnCtx);
                                  Navigator.pop(ctx);
                                  _addOrEditDialog(existing: dupItem);
                                },
                                child: const Text('تحديث موعده الحالي'),
                              ),
                            ],
                          ),
                        ),
                      );
                      return;
                    }

                    setState(() {
                      if (existing == null) {
                        items.insert(
                          0,
                          ClientAppointment(
                            id: DateTime.now().millisecondsSinceEpoch.toString(),
                            name: name,
                            phone: rawPhone,
                            location: locCtrl.text.trim(),
                            date: formatDate(selectedDate),
                            time: formattedTime,
                            notes: notesCtrl.text.trim(),
                          ),
                        );
                      } else {
                        existing.name = name;
                        existing.phone = rawPhone;
                        existing.location = locCtrl.text.trim();
                        existing.date = formatDate(selectedDate);
                        existing.time = formattedTime;
                        existing.notes = notesCtrl.text.trim();
                      }
                    });
                    _saveData();
                    Navigator.pop(ctx);
                  },
                  child: const Text('حفظ'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openSettingsDialog() {
    final confirmCtrl = TextEditingController(text: confirmTemplate);
    final apologyCtrl = TextEditingController(text: apologyTemplate);
    int tempHour = reminderHour;
    int tempMin = reminderMinute;
    bool tempEnabled = reminderEnabled;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: const Text('الرسائل المثبتة والتذكير الصباحي'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('تفعيل التذكير اليومي صباحاً'),
                      subtitle: Text(
                        'الساعة: ${tempHour.toString().padLeft(2, '0')}:${tempMin.toString().padLeft(2, '0')} صباحاً',
                      ),
                      value: tempEnabled,
                      onChanged: (v) => setDialogState(() => tempEnabled = v),
                    ),
                    if (tempEnabled)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.alarm),
                        label: const Text('تغيير وقت التذكير الصباحي'),
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(hour: tempHour, minute: tempMin),
                          );
                          if (picked != null) {
                            setDialogState(() {
                              tempHour = picked.hour;
                              tempMin = picked.minute;
                            });
                          }
                        },
                      ),
                    const Divider(),
                    const Text(
                      'رسالة تأكيد الحضور (يتم استبدال {name} و {date} و {time} تلقائياً):',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: confirmCtrl,
                      maxLines: 4,
                      decoration: const InputDecoration(border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'رسالة الاعتذار / التأجيل:',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: apologyCtrl,
                      maxLines: 4,
                      decoration: const InputDecoration(border: OutlineInputBorder()),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء'),
                ),
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      confirmTemplate = confirmCtrl.text;
                      apologyTemplate = apologyCtrl.text;
                      reminderHour = tempHour;
                      reminderMinute = tempMin;
                      reminderEnabled = tempEnabled;
                    });
                    _saveTemplatesAndReminder();
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('تم حفظ الرسائل والتذكير بنجاح')),
                    );
                  },
                  child: const Text('حفظ الإعدادات'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final todayStr = formatDate(DateTime.now());
    final filtered = items.where((item) {
      final matchesSearch = item.name.contains(searchQuery) ||
          item.phone.contains(searchQuery) ||
          item.location.contains(searchQuery);
      if (!matchesSearch) return false;
      if (filterMode == 'اليوم') {
        return item.date == todayStr;
      } else if (filterMode == 'قادم') {
        return item.status == 'قادم';
      }
      return true;
    }).toList();

    final todayCount = items.where((e) => e.date == todayStr).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('سونار أبو عمر', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.indigo.shade700,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'الرسائل المثبتة والتذكير',
            icon: const Icon(Icons.settings),
            onPressed: _openSettingsDialog,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            color: Colors.indigo.shade50,
            child: Column(
              children: [
                TextField(
                  onChanged: (v) => setState(() => searchQuery = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'ابحث بالاسم أو رقم الجوال أو الموقع...',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    ChoiceChip(
                      label: Text('الكل (${items.length})'),
                      selected: filterMode == 'الكل',
                      onSelected: (_) => setState(() => filterMode = 'الكل'),
                    ),
                    ChoiceChip(
                      label: Text('مواعيد اليوم ($todayCount)'),
                      selected: filterMode == 'اليوم',
                      onSelected: (_) => setState(() => filterMode = 'اليوم'),
                    ),
                    ChoiceChip(
                      label: const Text('القادمة'),
                      selected: filterMode == 'قادم',
                      onSelected: (_) => setState(() => filterMode = 'قادم'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text(
                      'لا توجد مواعيد مسجلة\nاضغط على زر (+) بالأسفل لإضافة عميل',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, color: Colors.grey),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(10),
                    itemCount: filtered.length,
                    itemBuilder: (ctx, i) {
                      final item = filtered[i];
                      return Card(
                        elevation: 2,
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 18,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.edit, color: Colors.indigo),
                                    onPressed: () => _addOrEditDialog(existing: item),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete, color: Colors.red),
                                    onPressed: () {
                                      setState(() => items.remove(item));
                                      _saveData();
                                    },
                                  ),
                                ],
                              ),
                              Text('الجوال: ${item.phone}',
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                              const SizedBox(height: 4),
                              Text(
                                'الموعد: ${item.date}  |  الساعة: ${item.time}',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.indigo.shade800,
                                ),
                              ),
                              if (item.location.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                InkWell(
                                  onTap: () => _openMapLocation(item.location),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.location_on, size: 18, color: Colors.red),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          'الموقع: ${item.location} (اضغط للفتح)',
                                          style: const TextStyle(
                                            color: Colors.blue,
                                            decoration: TextDecoration.underline,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              if (item.notes.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text('ملاحظات: ${item.notes}',
                                    style: const TextStyle(color: Colors.black54)),
                              ],
                              const Divider(),
                              Row(
                                children: [
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.green.shade700,
                                        foregroundColor: Colors.white,
                                      ),
                                      icon: const Icon(Icons.send, size: 18),
                                      label: const Text('واتساب: تأكيد الحضور'),
                                      onPressed: () {
                                        setState(() => item.status = 'تم التأكيد');
                                        _saveData();
                                        _openWhatsApp(item, confirmTemplate);
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.orange.shade800,
                                        foregroundColor: Colors.white,
                                      ),
                                      icon: const Icon(Icons.cancel_schedule_send, size: 18),
                                      label: const Text('واتساب: اعتذار'),
                                      onPressed: () {
                                        setState(() => item.status = 'معتذر');
                                        _saveData();
                                        _openWhatsApp(item, apologyTemplate);
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addOrEditDialog(),
        backgroundColor: Colors.indigo.shade700,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add),
        label: const Text('موعد جديد'),
      ),
    );
  }
}
