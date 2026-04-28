import 'package:flutter/material.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_config.dart';
import 'dart:async';
import 'dart:convert';

void main() => runApp(const FishSmartApp());

class FishSmartApp extends StatelessWidget {
  const FishSmartApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Smart Fish Monitoring',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
      home: const ControlScreen(),
    );
  }
}

// ─── Notification Model ──────────────────────────────────────────────────────
class AppNotification {
  final String id;
  final String title;
  final String message;
  final String icon; // icon name as string for JSON serialization
  final int colorValue;
  final DateTime timestamp;
  bool isRead;

  AppNotification({
    required this.id,
    required this.title,
    required this.message,
    required this.icon,
    required this.colorValue,
    required this.timestamp,
    this.isRead = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'message': message,
    'icon': icon,
    'colorValue': colorValue,
    'timestamp': timestamp.millisecondsSinceEpoch,
    'isRead': isRead,
  };

  factory AppNotification.fromJson(Map<String, dynamic> json) => AppNotification(
    id: json['id'] as String,
    title: json['title'] as String,
    message: json['message'] as String,
    icon: json['icon'] as String,
    colorValue: json['colorValue'] as int,
    timestamp: DateTime.fromMillisecondsSinceEpoch(json['timestamp'] as int),
    isRead: json['isRead'] as bool,
  );
}

class ControlScreen extends StatefulWidget {
  const ControlScreen({super.key});

  @override
  State<ControlScreen> createState() => _ControlScreenState();
}

class _ControlScreenState extends State<ControlScreen> {
  late MqttBrowserClient client;

  // ─── Sensor Values ────────────────────────────────────────────────────────
  double temperature = 0.0;
  double tdsValue    = 0.0;
  /// Raw distance (cm) from ultrasonic sensor to the water surface.
  /// Larger value = water is lower in the tank.
  double waterLevel  = 0.0;
  String connectionStatus = "Connecting...";

  // ─── Firebase Connection Status ───────────────────────────────────────────
  String firebaseStatus = "Initializing...";

  // ─── Fish Behavior (AI) ───────────────────────────────────────────────────
  String fishBehavior = "Normal ";

  // ─── Relay States ─────────────────────────────────────────────────────────
  bool _compStatus = false;
  bool _uvStatus   = false;
  bool _pumpStatus = false;

  // ─── Feeder State ─────────────────────────────────────────────────────────
  /// True while the ESP32 servo is physically running
  /// (between FEED_START → FEED_DONE).
  bool feedingInProgress = false;

  /// True during the 30-minute post-meal cooldown (after FEED_DONE).
  bool isRecentlyFed = false;

  /// Remaining cooldown seconds – displayed live on the disabled button.
  int cooldownRemaining = 0;

  Timer? _feedingCooldownTimer;
  Timer? _countdownTicker;

  // ─── Firestore Real-Time Listener ───────────────────────────────────────────
  StreamSubscription<DocumentSnapshot>? _sensorsSubscription;
  StreamSubscription<DocumentSnapshot>? _relaysSubscription;

  // ─── Navigation & Notifications ────────────────────────────────────────────
  int _currentIndex = 1; // middle tab (Dashboard) by default
  List<AppNotification> _notifications = [];
  int get _unreadCount => _notifications.where((n) => !n.isRead).length;

  // ─── Temperature Thresholds (°C) ──────────────────────────────────────────
  // Research: tropical fish thrive at 24–28 °C (Aquacadabra).
  //   < 22 °C  → too cold warning
  //   > 28 °C  → too hot warning
  //   > 30 °C  → critical / dangerous
  static const double tempMin      = 22.0;
  static const double tempMax      = 28.0;
  static const double tempCritical = 30.0;

  // ─── Water-Level Alert Threshold (cm) ─────────────────────────────────────
  // Alert when the sensor-to-surface gap exceeds 25 cm.
  static const double waterLevelAlert = 25.0;

  // ─── ESP32-CAM URL ────────────────────────────────────────────────────────
  final String esp32StreamUrl = "http://192.168.1.100:81/stream";

  // ─── Lifecycle ────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _loadNotifications();
    setupFirebase();
    setupMqtt();
  }

  // ─── Notification Storage ─────────────────────────────────────────────────
  static const _notifKey = 'smart_fish_notifications';

  Future<void> _loadNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_notifKey);
    if (raw != null) {
      final list = jsonDecode(raw) as List<dynamic>;
      setState(() {
        _notifications = list.map((e) => AppNotification.fromJson(e as Map<String, dynamic>)).toList();
      });
    }
  }

  Future<void> _saveNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_notifications.map((n) => n.toJson()).toList());
    await prefs.setString(_notifKey, encoded);
  }

  void _addNotification({
    required String title,
    required String message,
    required IconData icon,
    required Color color,
  }) {
    final notif = AppNotification(
      id: '${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      message: message,
      icon: icon.codePoint.toString(),
      colorValue: color.toARGB32(),
      timestamp: DateTime.now(),
    );
    setState(() {
      _notifications.insert(0, notif);
      // Keep only last 100 notifications
      if (_notifications.length > 100) {
        _notifications = _notifications.sublist(0, 100);
      }
    });
    _saveNotifications();
  }

  void _markAllAsRead() {
    bool changed = false;
    for (final n in _notifications) {
      if (!n.isRead) {
        n.isRead = true;
        changed = true;
      }
    }
    if (changed) {
      setState(() {});
      _saveNotifications();
    }
  }

  // ─── Firebase ─────────────────────────────────────────────────────────────
  Future<void> setupFirebase() async {
    try {
      await Firebase.initializeApp(options: firebaseOptions);
      setState(() => firebaseStatus = 'Connected ');
      _listenToSensors();
      _listenToRelays();
    } on FirebaseException catch (e) {
      setState(() => firebaseStatus = 'Error  (${e.code})');
    } catch (e) {
      setState(() => firebaseStatus = 'Failed ');
    }
  }

  // ─── Firestore Real-Time Relay Listener ───────────────────────────────────
  void _listenToRelays() {
    _relaysSubscription?.cancel();
    _relaysSubscription = FirebaseFirestore.instance
        .collection('aquacontrol')
        .doc('relays')
        .snapshots()
        .listen((DocumentSnapshot snapshot) {
      if (!mounted) return;
      if (snapshot.exists) {
        final data = snapshot.data() as Map<String, dynamic>;
        setState(() {
          _compStatus = (data['comp'] as bool?) ?? false;
          _uvStatus   = (data['uv']   as bool?) ?? false;
          _pumpStatus = (data['pump'] as bool?) ?? false;
        });
        debugPrint('Firestore relays update: comp=$_compStatus, uv=$_uvStatus, pump=$_pumpStatus');
      }
    }, onError: (e) {
      debugPrint('Firestore relays listen error: $e');
    });
  }

  // ─── Toggle Relay in Firestore ─────────────────────────────────────────────
  Future<void> _toggleRelay(String field, bool value) async {
    try {
      await FirebaseFirestore.instance
          .collection('aquacontrol')
          .doc('relays')
          .set({field: value}, SetOptions(merge: true));
      debugPrint('Toggled $field to $value');
    } catch (e) {
      debugPrint('Error toggling $field: $e');
    }
  }

  // ─── Firestore Real-Time Sensor Listener ──────────────────────────────────
  void _listenToSensors() {
    _sensorsSubscription?.cancel();
    _sensorsSubscription = FirebaseFirestore.instance
        .collection('aquacontrol')
        .doc('sensors')
        .snapshots()
        .listen((DocumentSnapshot snapshot) {
      if (!mounted) return;
      if (snapshot.exists) {
        final data = snapshot.data() as Map<String, dynamic>;
        final oldTemp = temperature;
        final oldTds = tdsValue;
        final oldWaterLevel = waterLevel;
        
        setState(() {
          temperature = (data['temp'] as num?)?.toDouble() ?? temperature;
          tdsValue    = (data['tds']  as num?)?.toDouble() ?? tdsValue;
          waterLevel  = (data['dist'] as num?)?.toDouble() ?? waterLevel;
        });
        debugPrint('Firestore sensors update: temp=$temperature, tds=$tdsValue, dist=$waterLevel');

        // Check for new alerts and generate notifications
        _checkAndNotify(oldTemp, oldTds, oldWaterLevel);
      }
    }, onError: (e) {
      debugPrint('Firestore sensors listen error: $e');
    });
  }

  void _checkAndNotify(double oldTemp, double oldTds, double oldWaterLevel) {
    // Water level alert
    final wasWaterLow = oldWaterLevel > waterLevelAlert;
    final isWaterLowNow = isWaterLow;
    if (!wasWaterLow && isWaterLowNow) {
      _addNotification(
        title: "Niveau d'eau bas",
        message: "Le niveau d'eau est à ${waterLevel.toStringAsFixed(0)} cm. Vérifiez une fuite ou ajoutez de l'eau.",
        icon: Icons.water_drop_outlined,
        color: Colors.red.shade900,
      );
    }

    // Temperature alert
    final oldTempStatus = _getTempStatus(oldTemp);
    final newTempStatus = tempStatus;
    if (oldTempStatus == "ok" && newTempStatus != "ok") {
      _addNotification(
        title: "Alerte Température",
        message: _tempAlertMessage,
        icon: Icons.thermostat,
        color: _tempAlertColor,
      );
    }

    // TDS alert
    final wasTdsHigh = oldTds > 500;
    final isTdsHighNow = isTdsHigh;
    if (!wasTdsHigh && isTdsHighNow) {
      _addNotification(
        title: "Qualité d'eau",
        message: "TDS ${tdsValue.toInt()} ppm trop élevé ! Effectuez un changement d'eau partiel.",
        icon: Icons.science_outlined,
        color: Colors.orange.shade800,
      );
    }
  }

  String _getTempStatus(double temp) {
    if (temp <= 0) return "ok";
    if (temp > tempCritical) return "critical";
    if (temp > tempMax) return "hot";
    if (temp < tempMin) return "cold";
    return "ok";
  }

  @override
  void dispose() {
    _sensorsSubscription?.cancel();
    _relaysSubscription?.cancel();
    _feedingCooldownTimer?.cancel();
    _countdownTicker?.cancel();
    client.disconnect();
    super.dispose();
  }

  // ─── MQTT ─────────────────────────────────────────────────────────────────
  Future<void> setupMqtt() async {
    final uniqueId = 'flutter_web_${DateTime.now().millisecondsSinceEpoch}';
    client = MqttBrowserClient.withPort('ws://test.mosquitto.org', uniqueId, 8080);
    client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
    client.keepAlivePeriod = 60;
    client.autoReconnect  = true;
    client.onConnected    = onConnected;
    client.onDisconnected = () =>
        setState(() => connectionStatus = 'Disconnected ❌');
    try {
      await client.connect();
    } catch (e) {
      setState(() => connectionStatus = 'Connection failed ❌');
    }
  }

  void onConnected() {
    setState(() => connectionStatus = 'Connected ✅');
    client.subscribe("aladin/water/#",       MqttQos.atMostOnce);
    client.subscribe("fish/behavior",        MqttQos.atMostOnce);
    // ★ NEW – feeder feedback from ESP32 servo controller
    client.subscribe("fish/feeder/status",   MqttQos.atLeastOnce);

    client.updates!.listen((List<MqttReceivedMessage<MqttMessage>> c) {
      final recMess = c[0].payload as MqttPublishMessage;
      final message = MqttPublishPayload.bytesToStringAsString(
          recMess.payload.message);
      parseSensorData(c[0].topic, message);
    });
  }

  // ─── Data Parser ──────────────────────────────────────────────────────────
  void parseSensorData(String topic, String data) {
    try {
      // ── AI Behavior ──────────────────────────────────────────────────────
      if (topic == "fish/behavior") {
        final oldBehavior = fishBehavior;
        setState(() {
          if (data == "HUNGRY" && !isRecentlyFed && !feedingInProgress) {
            fishBehavior = "AFFAMÉS 🟡";
          } else if (data == "STRESSED") {
            fishBehavior = "STRESS DÉTECTÉ 🔴";
          } else if (data == "ABNORMAL") {
            fishBehavior = "COMPORTEMENT ANORMAL ⚠️";
          } else if (data == "NORMAL") {
            fishBehavior = "Normal ✅";
          }
        });
        
        // Generate notification for urgent behavior changes
        if ((data == "STRESSED" || data == "ABNORMAL") && 
            !oldBehavior.contains("STRESS") && !oldBehavior.contains("ABNORMAL")) {
          _addNotification(
            title: "Alerte IA",
            message: fishBehavior,
            icon: Icons.warning_amber_rounded,
            color: Colors.red.shade900,
          );
        }
        return;
      }

      // ── ★ NEW – Servo feeder feedback ─────────────────────────────────────
      // ESP32 publishes to "fish/feeder/status":
      //   "FEED_START" → servo started rotating
      //   "FEED_DONE"  → servo finished, food fully distributed
      if (topic == "fish/feeder/status") {
        if (data == "FEED_START") {
          setState(() {
            feedingInProgress = true;
            fishBehavior = "Distribution en cours... 🥣";
          });
        } else if (data == "FEED_DONE") {
          _onFeedingDone();
        }
        return;
      }

      // ── Numeric Sensor Topics ─────────────────────────────────────────────
      final double value = double.parse(data.trim());
      setState(() {
        if (topic == "aladin/water/temperature") temperature = value;
        if (topic == "aladin/water/ph")          tdsValue    = value;
        if (topic == "aladin/water/level")       waterLevel  = value;
      });
    } catch (e) {
      debugPrint("Parse error [$topic]: $e");
    }
  }

  // ─── Feeder Logic ─────────────────────────────────────────────────────────

  /// Called when the ESP32 confirms FEED_DONE (servo fully stopped).
  void _onFeedingDone() {
    _feedingCooldownTimer?.cancel();
    _countdownTicker?.cancel();

    const cooldownMinutes = 30;
    setState(() {
      feedingInProgress = false;
      isRecentlyFed     = true;
      cooldownRemaining = cooldownMinutes * 60;
      fishBehavior      = "Repas terminé ✅";
    });

    // Live countdown on the button – ticks every second
    _countdownTicker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() => cooldownRemaining--);
      if (cooldownRemaining <= 0) t.cancel();
    });

    // Unlock button after 30 minutes
    _feedingCooldownTimer = Timer(const Duration(minutes: cooldownMinutes), () {
      if (!mounted) return;
      setState(() {
        isRecentlyFed     = false;
        cooldownRemaining = 0;
        fishBehavior      = "Normal ✅";
      });
    });
  }

  // ─── Commands ─────────────────────────────────────────────────────────────
  void sendCommand(String command) {
    if (client.connectionStatus?.state == MqttConnectionState.connected) {
      final builder = MqttClientPayloadBuilder()..addString(command);
      client.publishMessage(
          "fish/commands", MqttQos.exactlyOnce, builder.payload!);
      // Mark in-progress immediately; FEED_DONE from ESP32 will complete it
      if (command == "FEED") {
        setState(() {
          feedingInProgress = true;
          fishBehavior = "Distribution en cours... 🥣";
        });
      }
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text("Commande envoyée : $command"),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ─── Derived State ────────────────────────────────────────────────────────
  bool get isWaterLow  => waterLevel > waterLevelAlert;
  bool get isTdsHigh   => tdsValue > 500;

  /// "ok" | "cold" | "hot" | "critical"
  String get tempStatus {
    if (temperature <= 0)         return "ok"; // sensor not yet received
    if (temperature > tempCritical) return "critical";
    if (temperature > tempMax)      return "hot";
    if (temperature < tempMin)      return "cold";
    return "ok";
  }

  bool get isTempAlert => tempStatus != "ok";

  bool get isUrgent =>
      fishBehavior.contains("STRESS")   ||
      fishBehavior.contains("ABNORMAL") ||
      isWaterLow                        ||
      tempStatus == "critical";

  Color get _tempAlertColor {
    if (tempStatus == "critical") return Colors.red.shade900;
    if (tempStatus == "hot")      return Colors.deepOrange.shade700;
    return Colors.cyan.shade800; // cold
  }

  String get _tempAlertMessage {
    switch (tempStatus) {
      case "critical":
        return "CRITIQUE : Température ${temperature.toStringAsFixed(1)}°C ! "
               "Refroidir immédiatement.";
      case "hot":
        return "ALERTE : Température ${temperature.toStringAsFixed(1)}°C trop "
               "élevée (max ${tempMax.toInt()}°C).";
      case "cold":
        return "ALERTE : Température ${temperature.toStringAsFixed(1)}°C trop "
               "basse (min ${tempMin.toInt()}°C).";
      default:
        return "";
    }
  }

  bool get _feedButtonDisabled => feedingInProgress || isRecentlyFed;

  String get _feedButtonLabel {
    if (feedingInProgress) return "EN COURS...";
    if (isRecentlyFed) {
      final m = (cooldownRemaining ~/ 60).toString().padLeft(2, '0');
      final s = (cooldownRemaining  % 60).toString().padLeft(2, '0');
      return "NOURRI ($m:$s)";
    }
    return "NOURRIR";
  }

  // ─── UI Build ─────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Smart Fish Dashboard"),
        backgroundColor: Colors.blueAccent,
        foregroundColor: Colors.white,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: _connectionStatusPills(),
            ),
          )
        ],
      ),
      body: IndexedStack(
        index: _currentIndex,
        children: [
          _buildStreamPage(),
          _buildDashboardPage(),
          _buildNotificationsPage(),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          setState(() {
            _currentIndex = index;
            if (index == 2) {
              _markAllAsRead();
            }
          });
        },
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.videocam),
            label: 'Stream',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.notifications),
            label: 'Notifications',
          ),
        ],
      ),
    );
  }

  // ─── Tab 0: Stream Page ─────────────────────────────────────────────────────
  Widget _buildStreamPage() {
    return SingleChildScrollView(
      child: Column(
        children: [
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("📹 Direct ESP32-CAM",
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                const SizedBox(height: 8),
                Container(
                  height: 400,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: Colors.blueAccent),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.network(
                      esp32StreamUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Center(
                        child: Text("Caméra déconnectée",
                            style: TextStyle(color: Colors.white54)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Tab 1: Dashboard Page ───────────────────────────────────────────────────
  Widget _buildDashboardPage() {
    return SingleChildScrollView(
      child: Column(
        children: [
          // ── ALERT BANNERS (each issue gets its own banner) ───────────────
          if (isWaterLow)
            _alertBanner(
              color: Colors.red.shade900,
              icon: Icons.water_drop_outlined,
              message:
                  "URGENT : Niveau d'eau bas "
                  "(${waterLevel.toStringAsFixed(0)} cm) ! "
                  "Vérifiez une fuite ou ajoutez de l'eau.",
            ),
          if (isTempAlert)
            _alertBanner(
              color: _tempAlertColor,
              icon: Icons.thermostat,
              message: _tempAlertMessage,
            ),
          if (isTdsHigh)
            _alertBanner(
              color: Colors.orange.shade800,
              icon: Icons.science_outlined,
              message:
                  "QUALITÉ EAU : TDS ${tdsValue.toInt()} ppm trop élevé ! "
                  "Effectuez un changement d'eau partiel.",
            ),
          if (isUrgent || fishBehavior.contains("AFFAMÉS"))
            _alertBanner(
              color: (fishBehavior.contains("STRESS") ||
                      fishBehavior.contains("ABNORMAL"))
                  ? Colors.red.shade900
                  : Colors.orange.shade800,
              icon: Icons.warning_amber_rounded,
              message: "ALERTE IA : $fishBehavior",
            ),
          // ── AI Surveillance Card ────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: isUrgent
                    ? Colors.red.shade50
                    : Colors.green.shade50,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(
                    color: isUrgent ? Colors.red : Colors.green),
              ),
              child: Column(
                children: [
                  const Text("SURVEILLANCE IA",
                      style: TextStyle(fontSize: 10, color: Colors.grey)),
                  const SizedBox(height: 4),
                  Text(
                    fishBehavior,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: isUrgent
                          ? Colors.red
                          : Colors.green.shade800,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // ── Sensor Tiles ─────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Row(
              children: [
                _sensorTile(
                  "Temp.",
                  "${temperature.toStringAsFixed(1)}°C",
                  Icons.thermostat,
                  isTempAlert ? _tempAlertColor : Colors.orange,
                ),
                _sensorTile(
                  "TDS",
                  "${tdsValue.toInt()} ppm",
                  Icons.opacity,
                  isTdsHigh ? Colors.red : Colors.blue,
                ),
                _sensorTile(
                  "Niveau Eau",
                  isWaterLow ? "BAS ⚠️" : "OK ✅",
                  Icons.water,
                  isWaterLow ? Colors.red : Colors.cyan,
                ),
              ],
            ),
          ),
          // ── Temperature Range Indicator bar ──────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: 16.0, vertical: 8.0),
            child: _tempRangeBar(),
          ),
          const SizedBox(height: 6),
          // ── Feeder Status Banner ──────────────────────────────────────────
          if (feedingInProgress || isRecentlyFed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: feedingInProgress
                      ? Colors.blue.shade50
                      : Colors.green.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: feedingInProgress
                          ? Colors.blue
                          : Colors.green),
                ),
                child: Row(
                  children: [
                    Icon(
                      feedingInProgress
                          ? Icons.settings_outlined
                          : Icons.check_circle_outline,
                      color: feedingInProgress
                          ? Colors.blue
                          : Colors.green,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        feedingInProgress
                            ? "Servo en rotation – distribution en cours..."
                            : "Nourrissage terminé. Prochain repas dans "
                              "${(cooldownRemaining ~/ 60).toString().padLeft(2, '0')}:"
                              "${(cooldownRemaining % 60).toString().padLeft(2, '0')}.",
                        style: TextStyle(
                          color: feedingInProgress
                              ? Colors.blue.shade800
                              : Colors.green.shade800,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          // ── Relay Controls ───────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Card(
              elevation: 2,
              child: Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.all(12.0),
                    child: Text(
                      "Contrôles Relais",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  SwitchListTile(
                    title: const Text("Compresseur"),
                    subtitle: Text(_compStatus ? "Activé" : "Désactivé"),
                    value: _compStatus,
                    onChanged: (bool value) {
                      _toggleRelay('comp', value);
                    },
                    secondary: Icon(
                      _compStatus ? Icons.ac_unit : Icons.ac_unit_outlined,
                      color: _compStatus ? Colors.blue : Colors.grey,
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text("Lampe UV"),
                    subtitle: Text(_uvStatus ? "Activée" : "Désactivée"),
                    value: _uvStatus,
                    onChanged: (bool value) {
                      _toggleRelay('uv', value);
                    },
                    secondary: Icon(
                      _uvStatus ? Icons.lightbulb : Icons.lightbulb_outline,
                      color: _uvStatus ? Colors.purple : Colors.grey,
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text("Pompe"),
                    subtitle: Text(_pumpStatus ? "Activée" : "Désactivée"),
                    value: _pumpStatus,
                    onChanged: (bool value) {
                      _toggleRelay('pump', value);
                    },
                    secondary: Icon(
                      _pumpStatus ? Icons.water_drop : Icons.water_drop_outlined,
                      color: _pumpStatus ? Colors.cyan : Colors.grey,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  // ─── Tab 2: Notifications Page ───────────────────────────────────────────────
  Widget _buildNotificationsPage() {
    if (_notifications.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.notifications_none, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text(
              "Aucune notification",
              style: TextStyle(fontSize: 18, color: Colors.grey),
            ),
          ],
        ),
      );
    }

    final unread = _notifications.where((n) => !n.isRead).toList();
    final read = _notifications.where((n) => n.isRead).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (unread.isNotEmpty) ...[
          const Text(
            "Non lues",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...unread.map((n) => _notificationTile(n)),
          const SizedBox(height: 24),
        ],
        if (read.isNotEmpty) ...[
          const Text(
            "Lues",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          ...read.map((n) => _notificationTile(n)),
        ],
      ],
    );
  }

  Widget _notificationTile(AppNotification n) {
    final iconData = IconData(int.parse(n.icon), fontFamily: 'MaterialIcons');
    final color = Color(n.colorValue);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: n.isRead ? 0 : 2,
      child: ListTile(
        leading: Icon(iconData, color: color),
        title: Text(n.title, style: TextStyle(fontWeight: n.isRead ? FontWeight.normal : FontWeight.bold)),
        subtitle: Text(n.message),
        trailing: Text(
          _formatTimestamp(n.timestamp),
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ),
    );
  }

  String _formatTimestamp(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return "À l'instant";
    if (diff.inMinutes < 60) return "Il y a ${diff.inMinutes} min";
    if (diff.inHours < 24) return "Il y a ${diff.inHours} h";
    return "Il y a ${diff.inDays} j";
  }

  // ─── Helper Widgets ───────────────────────────────────────────────────────

  Widget _alertBanner({
    required Color color,
    required IconData icon,
    required String message,
  }) {
    return Container(
      width: double.infinity,
      padding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      color: color,
      child: Row(
        children: [
          Icon(icon, color: Colors.white, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sensorTile(
      String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            children: [
              Icon(icon, color: color, size: 28),
              const SizedBox(height: 5),
              Text(label,
                  style: const TextStyle(fontSize: 10, color: Colors.grey)),
              Text(value,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
      ),
    );
  }

  /// Small indicator row showing the current temp vs the safe zone.
  Widget _tempRangeBar() {
    final Color dotColor;
    final String label;
    switch (tempStatus) {
      case "critical":
        dotColor = Colors.red.shade900;
        label    = "Critique 🔴";
        break;
      case "hot":
        dotColor = Colors.deepOrange;
        label    = "Trop chaud ⚠️";
        break;
      case "cold":
        dotColor = Colors.cyan.shade700;
        label    = "Trop froid ⚠️";
        break;
      default:
        dotColor = Colors.green;
        label    = "Optimal ✅";
    }
    return Row(
      children: [
        const Icon(Icons.thermostat, size: 16, color: Colors.grey),
        const SizedBox(width: 6),
        Text(
          "Zone temp. : $label  "
          "(${tempMin.toInt()}–${tempMax.toInt()}°C pour poissons tropicaux)",
          style: TextStyle(fontSize: 11, color: dotColor),
        ),
        const Spacer(),
        Container(
          width: 12, height: 12,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
      ],
    );
  }

  /// Aesthetic dual-status pill widget for AppBar.
  /// Shows MQTT and Firebase connection status side-by-side.
  Widget _connectionStatusPills() {
    final bool mqttOk = connectionStatus.contains('Connected');
    final bool firebaseOk = firebaseStatus.contains('Connected');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // MQTT Status Pill
          _statusPill(
            label: 'MQTT',
            isConnected: mqttOk,
            icon: mqttOk ? Icons.wifi : Icons.wifi_off,
          ),
          const SizedBox(width: 6),
          // Divider
          Container(width: 1, height: 14, color: Colors.white.withOpacity(0.3)),
          const SizedBox(width: 6),
          // Firebase Status Pill
          _statusPill(
            label: 'FB',
            isConnected: firebaseOk,
            icon: firebaseOk ? Icons.cloud_done : Icons.cloud_off,
          ),
        ],
      ),
    );
  }

  /// Individual status pill used inside [_connectionStatusPills].
  Widget _statusPill({
    required String label,
    required bool isConnected,
    required IconData icon,
  }) {
    final Color color = isConnected ? Colors.greenAccent : Colors.redAccent;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 12),
        const SizedBox(width: 3),
        Text(
          label,
          style: TextStyle(
            color: Colors.white,
            fontSize: 9,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }
}
//
//   void mqttCallback(char* topic, byte* payload, unsigned int len) {
//     String msg = "";
//     for (int i = 0; i < len; i++) msg += (char)payload[i];
//
//     if (String(topic) == "fish/commands" && msg == "FEED") {
//       mqttClient.publish("fish/feeder/status", "FEED_START");
//       servoMotor.write(90);    // open position – food falls
//       delay(2000);             // adjust duration to your feeder design
//       servoMotor.write(0);     // close position
//       delay(300);
//       mqttClient.publish("fish/feeder/status", "FEED_DONE");
//     }
//   }
//
//  Topics summary:
//   fish/commands        ← app sends "FEED" | "WATER_ON"
//   fish/feeder/status   → ESP32 sends "FEED_START" then "FEED_DONE"
//   fish/behavior        → ESP32/AI sends "HUNGRY"|"STRESSED"|"ABNORMAL"|"NORMAL"
//   aladin/water/temperature → float °C
//   aladin/water/ph          → float (TDS ppm in this app)
//   aladin/water/level       → float cm (ultrasonic distance to surface)