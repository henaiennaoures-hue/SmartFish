# Smart Fish App - Complete Code Documentation

## Table of Contents
1. [Project Overview](#project-overview)
2. [Project Structure](#project-structure)
3. [Dependencies](#dependencies)
4. [Main Application (lib/main.dart)](#main-application-libmaindart)
5. [Configuration Files](#configuration-files)
6. [Test Files](#test-files)

---

## Project Overview

**Smart Fish App** is a Flutter-based IoT monitoring application for fish tank management. It integrates with ESP32 hardware via MQTT protocol to monitor water parameters, control an automatic fish feeder, and display live camera feeds with AI-based fish behavior analysis.

### Key Features
- Real-time sensor monitoring (temperature, TDS/water quality, water level)
- MQTT-based communication with ESP32 hardware
- Live ESP32-CAM video streaming
- AI-powered fish behavior detection (hungry, stressed, abnormal)
- Automatic fish feeder with cooldown timer (30-minute restriction)
- Alert system for critical conditions
- Material Design 3 UI with French language interface

---

## Project Structure

```
smart_fish_app/
├── lib/
│   ├── main.dart              # Main application code
│   └── firebase_config.dart   # Firebase web SDK configuration
├── test/
│   └── widget_test.dart       # Widget tests
├── android/                   # Android platform files
├── ios/                       # iOS platform files
├── linux/                     # Linux platform files
├── macos/                     # macOS platform files
├── windows/                   # Windows platform files
├── web/                       # Web platform files
├── pubspec.yaml               # Project dependencies
├── analysis_options.yaml      # Dart analyzer configuration
├── .gitignore                 # Git ignore rules
├── README.md                  # Project readme
└── yolo11n.pt                 # YOLO AI model file (computer vision)
```

---

## Dependencies

### pubspec.yaml

```yaml
name: smart_fish_app
description: "A new Flutter project."
version: 1.0.0+1
```

**Environment:**
- Dart SDK: ^3.11.1

**Dependencies:**
- `flutter` - Flutter SDK
- `mqtt_client: ^10.0.0` - MQTT client for IoT communication
- `firebase_core: ^3.0.0` - Firebase core SDK for Flutter
- `cupertino_icons: ^1.0.8` - iOS-style icons

**Dev Dependencies:**
- `flutter_test` - Flutter testing framework
- `flutter_lints: ^6.0.0` - Linting rules for Flutter

---

## Main Application (lib/main.dart)

### Imports

```dart
import 'package:flutter/material.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_browser_client.dart';
import 'dart:async';
```

**Purpose:**
- `material.dart` - Flutter Material Design widgets
- `mqtt_client` - MQTT protocol implementation for IoT communication
- `mqtt_browser_client.dart` - WebSocket-based MQTT client for web
- `dart:async` - Timer and asynchronous programming support

---

### Entry Point

```dart
void main() => runApp(const FishSmartApp());
```

**Purpose:** Application entry point that launches the FishSmartApp widget.

---

### FishSmartApp Class (Lines 8-20)

```dart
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
```

**Purpose:** Root widget that configures the MaterialApp with:
- Debug banner disabled for clean UI
- Material Design 3 theme with blue color scheme
- ControlScreen as the home screen

---

### ControlScreen Class (Lines 22-636)

#### Class Definition (Lines 22-27)

```dart
class ControlScreen extends StatefulWidget {
  const ControlScreen({super.key});

  @override
  State<ControlScreen> createState() => _ControlScreenState();
}
```

**Purpose:** StatefulWidget that manages the main dashboard UI and state.

---

#### State Variables (Lines 30-56)

```dart
late MqttBrowserClient client;

// ─── Sensor Values ────────────────────────────────────────────────────────
double temperature = 0.0;
double tdsValue    = 0.0;
/// Raw distance (cm) from ultrasonic sensor to the water surface.
/// Larger value = water is lower in the tank.
double waterLevel  = 0.0;
String connectionStatus = "Connecting...";

// ─── Fish Behavior (AI) ───────────────────────────────────────────────────
String fishBehavior = "Normal ✅";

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
```

**Purpose:**
- `client` - MQTT browser client instance
- `temperature` - Water temperature in Celsius
- `tdsValue` - Total Dissolved Solids (water quality) in ppm
- `waterLevel` - Distance from sensor to water surface (cm)
- `connectionStatus` - MQTT connection status text
- `fishBehavior` - AI-detected fish behavior status
- `feedingInProgress` - Whether servo is currently feeding
- `isRecentlyFed` - Whether fish were recently fed (cooldown active)
- `cooldownRemaining` - Seconds remaining in cooldown
- `_feedingCooldownTimer` - Timer for 30-minute cooldown
- `_countdownTicker` - Timer for live countdown display

---

#### Threshold Constants (Lines 57-68)

```dart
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
```

**Purpose:** Safety thresholds based on tropical fish research:
- Below 22°C: Too cold warning
- Above 28°C: Too hot warning
- Above 30°C: Critical danger
- Water level > 25cm: Low water alert

---

#### ESP32-CAM URL (Lines 70-71)

```dart
final String esp32StreamUrl = "http://192.168.1.100:81/stream";
```

**Purpose:** URL for live video stream from ESP32-CAM module on local network.

---

### Lifecycle Methods

#### initState (Lines 74-78)

```dart
@override
void initState() {
  super.initState();
  setupMqtt();
}
```

**Purpose:** Initializes the MQTT connection when widget is first created.

#### dispose (Lines 80-86)

```dart
@override
void dispose() {
  _feedingCooldownTimer?.cancel();
  _countdownTicker?.cancel();
  client.disconnect();
  super.dispose();
}
```

**Purpose:** Cleanup:
- Cancels active timers
- Disconnects MQTT client
- Prevents memory leaks

---

### MQTT Implementation

#### setupMqtt (Lines 88-103)

```dart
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
```

**Purpose:** Establishes MQTT connection:
- Generates unique client ID with timestamp
- Connects to public MQTT broker (test.mosquitto.org) via WebSocket
- Port 8080 for WebSocket connection
- 60-second keep-alive period
- Auto-reconnect enabled
- Sets connection status callbacks

---

#### onConnected (Lines 105-118)

```dart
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
```

**Purpose:** MQTT connection successful callback:
- Updates connection status
- Subscribes to topics:
  - `aladin/water/#` - All water sensor data (QoS 0)
  - `fish/behavior` - AI behavior analysis (QoS 0)
  - `fish/feeder/status` - Feeder feedback (QoS 1)
- Listens for incoming messages and routes to parser

---

### Data Parser

#### parseSensorData (Lines 120-165)

```dart
void parseSensorData(String topic, String data) {
  try {
    // ── AI Behavior ──────────────────────────────────────────────────────
    if (topic == "fish/behavior") {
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
```

**Purpose:** Parses incoming MQTT messages by topic:
- **fish/behavior**: Updates fish behavior state (Hungry, Stressed, Abnormal, Normal)
- **fish/feeder/status**: Tracks feeder operation (FEED_START, FEED_DONE)
- **aladin/water/temperature**: Updates temperature value
- **aladin/water/ph**: Updates TDS value (note: topic name says PH but stores TDS)
- **aladin/water/level**: Updates water level value

---

### Feeder Logic

#### _onFeedingDone (Lines 169-198)

```dart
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
```

**Purpose:** Handles completion of feeding cycle:
- Cancels existing timers
- Sets 30-minute cooldown
- Starts live countdown ticker (updates every second)
- Schedules cooldown timer to unlock button after 30 minutes
- Updates UI states appropriately

---

### Command Sending

#### sendCommand (Lines 200-220)

```dart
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
```

**Purpose:** Sends commands to ESP32 via MQTT:
- Publishes to `fish/commands` topic with QoS 2 (exactly once)
- For FEED command, immediately sets feedingInProgress state
- Shows confirmation snackbar
- Commands: "FEED", "WATER_ON"

---

### Derived State Getters

#### isWaterLow (Line 223)

```dart
bool get isWaterLow  => waterLevel > waterLevelAlert;
```

**Purpose:** Returns true if water level exceeds alert threshold (25cm).

#### isTdsHigh (Line 224)

```dart
bool get isTdsHigh   => tdsValue > 500;
```

**Purpose:** Returns true if TDS exceeds 500 ppm (water quality alert).

#### tempStatus (Lines 226-233)

```dart
String get tempStatus {
  if (temperature <= 0)         return "ok"; // sensor not yet received
  if (temperature > tempCritical) return "critical";
  if (temperature > tempMax)      return "hot";
  if (temperature < tempMin)      return "cold";
  return "ok";
}
```

**Purpose:** Returns temperature status:
- "ok": Within safe range (22-28°C) or no data yet
- "critical": Above 30°C (dangerous)
- "hot": Above 28°C (warning)
- "cold": Below 22°C (warning)

#### isTempAlert (Line 235)

```dart
bool get isTempAlert => tempStatus != "ok";
```

**Purpose:** Returns true if temperature is outside safe range.

#### isUrgent (Lines 237-241)

```dart
bool get isUrgent =>
    fishBehavior.contains("STRESS")   ||
    fishBehavior.contains("ABNORMAL") ||
    isWaterLow                        ||
    tempStatus == "critical";
```

**Purpose:** Returns true for critical conditions requiring immediate attention:
- Fish stressed
- Abnormal fish behavior
- Low water level
- Critical temperature

---

### UI Helper Getters

#### _tempAlertColor (Lines 243-247)

```dart
Color get _tempAlertColor {
  if (tempStatus == "critical") return Colors.red.shade900;
  if (tempStatus == "hot")      return Colors.deepOrange.shade700;
  return Colors.cyan.shade800; // cold
}
```

**Purpose:** Returns appropriate color for temperature alerts.

#### _tempAlertMessage (Lines 249-263)

```dart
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
```

**Purpose:** Returns French language alert messages for temperature issues.

#### _feedButtonDisabled (Line 265)

```dart
bool get _feedButtonDisabled => feedingInProgress || isRecentlyFed;
```

**Purpose:** Returns true if feed button should be disabled (during feeding or cooldown).

#### _feedButtonLabel (Lines 267-275)

```dart
String get _feedButtonLabel {
  if (feedingInProgress) return "EN COURS...";
  if (isRecentlyFed) {
    final m = (cooldownRemaining ~/ 60).toString().padLeft(2, '0');
    final s = (cooldownRemaining  % 60).toString().padLeft(2, '0');
    return "NOURRI ($m:$s)";
  }
  return "NOURRIR";
}
```

**Purpose:** Returns button label:
- "EN COURS..." during feeding
- "NOURRI (MM:SS)" during cooldown with countdown
- "NOURRIR" when ready to feed

---

### UI Build Method

#### build (Lines 278-543)

```dart
@override
Widget build(BuildContext context) {
  return Scaffold(
    appBar: AppBar(
      title: const Text("Smart Fish Dashboard"),
      backgroundColor: Colors.blueAccent,
      foregroundColor: Colors.white,
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 15),
          child: Center(
            child: Text(connectionStatus,
                style: const TextStyle(fontSize: 10)),
          ),
        )
      ],
    ),
    body: SingleChildScrollView(
      child: Column(
        children: [
          // Alert banners
          // AI Surveillance card
          // Sensor tiles
          // Temperature range bar
          // ESP32-CAM live stream
          // Feeder status banner
          // Action buttons
        ],
      ),
    ),
  );
}
```

**Purpose:** Builds the main UI with:
- AppBar with connection status
- Scrollable body with column layout
- Alert banners for critical conditions
- AI surveillance status card
- Sensor value tiles
- Temperature range indicator
- Live camera stream
- Feeder status banner
- Control buttons

---

### Alert Banners (Lines 299-339)

```dart
// 1. Water level too low
if (isWaterLow)
  _alertBanner(
    color: Colors.red.shade900,
    icon: Icons.water_drop_outlined,
    message:
        "URGENT : Niveau d'eau bas "
        "(${waterLevel.toStringAsFixed(0)} cm) ! "
        "Vérifiez une fuite ou ajoutez de l'eau.",
  ),

// 2. Temperature out of range
if (isTempAlert)
  _alertBanner(
    color: _tempAlertColor,
    icon: Icons.thermostat,
    message: _tempAlertMessage,
  ),

// 3. TDS / water quality
if (isTdsHigh)
  _alertBanner(
    color: Colors.orange.shade800,
    icon: Icons.science_outlined,
    message:
        "QUALITÉ EAU : TDS ${tdsValue.toInt()} ppm trop élevé ! "
        "Effectuez un changement d'eau partiel.",
  ),

// 4. Fish behavior / AI
if (isUrgent || fishBehavior.contains("AFFAMÉS"))
  _alertBanner(
    color: (fishBehavior.contains("STRESS") ||
            fishBehavior.contains("ABNORMAL"))
        ? Colors.red.shade900
        : Colors.orange.shade800,
    icon: Icons.warning_amber_rounded,
    message: "ALERTE IA : $fishBehavior",
  ),
```

**Purpose:** Conditional alert banners displayed when:
- Water level is low (red)
- Temperature is out of range (red/orange/cyan)
- TDS is high (orange)
- Fish behavior is urgent or hungry (red/orange)

---

### AI Surveillance Card (Lines 341-374)

```dart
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
```

**Purpose:** Displays AI fish behavior status with color coding:
- Red background/border for urgent conditions
- Green background/border for normal conditions
- Large bold text for behavior status

---

### Sensor Tiles (Lines 376-401)

```dart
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
```

**Purpose:** Three sensor tiles displaying:
- Temperature with alert color
- TDS with alert color
- Water level status

---

### Temperature Range Bar (Lines 403-408)

```dart
Padding(
  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
  child: _tempRangeBar(),
),
```

**Purpose:** Displays temperature range indicator widget.

---

### ESP32-CAM Live Stream (Lines 412-443)

```dart
Padding(
  padding: const EdgeInsets.symmetric(horizontal: 16.0),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text("📹 Direct ESP32-CAM",
          style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Container(
        height: 220,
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
```

**Purpose:** Displays live video stream from ESP32-CAM:
- 220px height container
- Black background with blue border
- Rounded corners
- Shows "Caméra déconnectée" if stream unavailable

---

### Feeder Status Banner (Lines 447-494)

```dart
if (feedingInProgress || isRecentlyFed)
  Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16.0),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
```

**Purpose:** Displays feeder status:
- Blue banner during feeding with gear icon
- Green banner after feeding with check icon
- Shows countdown to next meal during cooldown

---

### Action Buttons (Lines 496-536)

```dart
Padding(
  padding: const EdgeInsets.all(16.0),
  child: Wrap(
    spacing: 15,
    runSpacing: 10,
    alignment: WrapAlignment.center,
    children: [
      ElevatedButton.icon(
        onPressed: _feedButtonDisabled
            ? null
            : () => sendCommand("FEED"),
        icon: feedingInProgress
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.restaurant),
        label: Text(_feedButtonLabel),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.green,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.grey.shade300,
          disabledForegroundColor: Colors.grey.shade700,
        ),
      ),
      ElevatedButton.icon(
        onPressed: () => sendCommand("WATER_ON"),
        icon: const Icon(Icons.water_drop),
        label: const Text("AJOUTER EAU"),
        style: ElevatedButton.styleFrom(
            backgroundColor: Colors.blue,
            foregroundColor: Colors.white),
      ),
    ],
  ),
),
```

**Purpose:** Two action buttons:
- **Feed button**: Green, sends "FEED" command, disabled during feeding/cooldown, shows countdown
- **Add water button**: Blue, sends "WATER_ON" command

---

### Helper Widgets

#### _alertBanner (Lines 547-574)

```dart
Widget _alertBanner({
  required Color color,
  required IconData icon,
  required String message,
}) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
```

**Purpose:** Creates alert banner with colored background, icon, and message text.

---

#### _sensorTile (Lines 576-596)

```dart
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
```

**Purpose:** Creates sensor tile card with icon, label, and value.

---

#### _tempRangeBar (Lines 598-635)

```dart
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
```

**Purpose:** Temperature range indicator with:
- Status label (Critique/Trop chaud/Trop froid/Optimal)
- Safe range text (22-28°C)
- Colored dot indicator

---

### ESP32 Arduino Documentation (Lines 638-664)

```dart
// ═══════════════════════════════════════════════════════════════════════════
//  ESP32 SIDE – Arduino snippet for "fish/feeder/status"
// ═══════════════════════════════════════════════════════════════════════════
//
//  In your MQTT callback, react to "fish/commands":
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
```

**Purpose:** Documentation for ESP32 Arduino code:
- MQTT callback example for handling FEED command
- Servo motor control sequence
- Topic summary for communication protocol

---

## MQTT Topic Summary

### Topics Subscribed by App
- `aladin/water/#` - All water sensor data
- `fish/behavior` - AI behavior analysis
- `fish/feeder/status` - Feeder operation feedback

### Topics Published by App
- `fish/commands` - Control commands (FEED, WATER_ON)

### Topics Published by ESP32
- `fish/feeder/status` - "FEED_START", "FEED_DONE"
- `fish/behavior` - "HUNGRY", "STRESSED", "ABNORMAL", "NORMAL"
- `aladin/water/temperature` - Temperature in °C
- `aladin/water/ph` - TDS in ppm (note: topic naming inconsistency)
- `aladin/water/level` - Water level in cm

---

## Configuration Files

### analysis_options.yaml

```yaml
# Configures Dart analyzer for static analysis
include: package:flutter_lints/flutter.yaml

linter:
  rules:
    # Custom lint rules can be enabled/disabled here
```

**Purpose:** Enables Flutter linting rules for code quality and best practices.

---

### .gitignore

**Purpose:** Specifies files to ignore in Git version control:
- Build artifacts (.dart_tool/, build/)
- IDE files (.idea/, *.iml)
- Platform-specific builds
- Dependency caches
- Logs and temporary files

---

## Test Files

### test/widget_test.dart

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_fish_app/main.dart';

void main() {
  testWidgets('Counter increments smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const FishSmartApp());
    expect(find.text('0'), findsOneWidget);
    expect(find.text('1'), findsNothing);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump();
    expect(find.text('0'), findsNothing);
    expect(find.text('1'), findsOneWidget);
  });
}
```

**Purpose:** Basic Flutter widget test (default template):
- Tests that app can be built
- Note: This test is outdated (looks for counter that doesn't exist in current app)
- Should be updated to test actual app functionality

---

## Firebase Configuration (lib/firebase_config.dart)

```dart
import 'package:firebase_core/firebase_core.dart';

const FirebaseOptions firebaseOptions = FirebaseOptions(
  apiKey: "AIzaSyAbr7ahFquarZVmDXmwPmZYOU_UaaRJFQE",
  authDomain: "rassss-e1335.firebaseapp.com",
  projectId: "rassss-e1335",
  storageBucket: "rassss-e1335.firebasestorage.app",
  messagingSenderId: "1033681432100",
  appId: "1:1033681432100:web:333a9bbb3ff8b242b7f2b1",
);
```

**Purpose:** Stores the Firebase web SDK configuration options. Imported by `main.dart` to initialize Firebase on app startup.

---

## Firebase Integration in main.dart

### New Imports

```dart
import 'package:firebase_core/firebase_core.dart';
import 'firebase_config.dart';
```

**Purpose:**
- `firebase_core` - Firebase initialization for Flutter
- `firebase_config.dart` - Local Firebase options configuration

### New State Variable

```dart
String firebaseStatus = "Initializing...";
```

**Purpose:** Tracks Firebase connection status (Initializing... / Connected ✅ / Error ❌ / Failed ❌).

### setupFirebase Method

```dart
Future<void> setupFirebase() async {
  try {
    await Firebase.initializeApp(options: firebaseOptions);
    setState(() => firebaseStatus = 'Connected ✅');
  } on FirebaseException catch (e) {
    setState(() => firebaseStatus = 'Error ❌ (${e.code})');
  } catch (e) {
    setState(() => firebaseStatus = 'Failed ❌');
  }
}
```

**Purpose:** Initializes Firebase with the web configuration options. Called in `initState()` before `setupMqtt()`.

### Updated initState

```dart
@override
void initState() {
  super.initState();
  setupFirebase();
  setupMqtt();
}
```

**Purpose:** Now initializes both Firebase and MQTT on startup.

---

### _connectionStatusPills Widget

```dart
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
        _statusPill(
          label: 'MQTT',
          isConnected: mqttOk,
          icon: mqttOk ? Icons.wifi : Icons.wifi_off,
        ),
        const SizedBox(width: 6),
        Container(width: 1, height: 14, color: Colors.white.withOpacity(0.3)),
        const SizedBox(width: 6),
        _statusPill(
          label: 'FB',
          isConnected: firebaseOk,
          icon: firebaseOk ? Icons.cloud_done : Icons.cloud_off,
        ),
      ],
    ),
  );
}
```

**Purpose:** Aesthetic dual-status indicator displayed in the AppBar actions. Shows both MQTT and Firebase connection status in a rounded pill-shaped container with semi-transparent background.

**Design Details:**
- Rounded container with `Colors.white.withOpacity(0.15)`
- Two pills separated by a thin vertical divider
- MQTT uses WiFi icons (wifi / wifi_off)
- Firebase uses Cloud icons (cloud_done / cloud_off)
- Green accent for connected, red accent for disconnected

### _statusPill Widget

```dart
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
```

**Purpose:** Reusable individual status pill with icon and label. Used inside `_connectionStatusPills()`.

---

## Additional Files

### yolo11n.pt

**Purpose:** YOLO (You Only Look Once) neural network model file for computer vision/AI fish behavior detection. This is a pre-trained model used by the ESP32 or backend AI system to analyze fish behavior from camera feeds.

---

## Key Technical Concepts

### MQTT Protocol
- Uses WebSocket connection (ws://test.mosquitto.org:8080)
- Quality of Service (QoS) levels:
  - QoS 0 (atMostOnce): Fire and forget, used for sensor data
  - QoS 1 (atLeastOnce): Guaranteed delivery, used for feeder status
  - QoS 2 (exactlyOnce): Exactly once delivery, used for commands

### State Management
- Uses StatefulWidget with setState
- Reactive updates via MQTT message callbacks
- Timer-based countdown for feeder cooldown

### UI Design
- Material Design 3
- French language interface
- Color-coded alerts (red for critical, orange for warnings, green for normal)
- Responsive layout with Wrap and SingleChildScrollView

### Safety Features
- 30-minute feeding cooldown prevents overfeeding
- Temperature thresholds based on tropical fish research
- Water level leak detection
- TDS monitoring for water quality

---

## Hardware Requirements

### ESP32 Components
- ESP32 microcontroller with WiFi
- ESP32-CAM module for video streaming
- Temperature sensor (DS18B20 or similar)
- TDS sensor
- Ultrasonic distance sensor (HC-SR04) for water level
- Servo motor for automatic feeder
- MQTT client library (PubSubClient for Arduino)

### Network
- Local WiFi network (192.168.1.x range)
- MQTT broker (test.mosquitto.org or local broker)
- ESP32-CAM accessible at http://192.168.1.100:81/stream

---

## Future Improvements

1. **Update tests**: Replace counter test with actual app functionality tests
2. **Local MQTT broker**: Use local broker instead of public test.mosquitto.org
3. **Configuration file**: Make ESP32-CAM URL and MQTT broker configurable
4. **History logging**: Add sensor data history and charts
5. **Push notifications**: Alert user when away from app
6. **Multiple tanks**: Support multiple fish tanks
7. **Settings screen**: Allow user to customize thresholds
8. **Error handling**: Improve error handling for network issues
9. **Offline mode**: Cache data when offline
10. **Authentication**: Add MQTT authentication for security

---

## Deployment

### Web Deployment
- Built for web platform (uses MqttBrowserClient)
- Can be deployed to Firebase Hosting, Netlify, or any web server
- Requires WebSocket support

### Mobile Deployment
- Can be adapted for Android/iOS by using MqttClient instead of MqttBrowserClient
- Requires platform-specific MQTT client configuration

---

## License

This is a private project (publish_to: 'none' in pubspec.yaml).

---

*Documentation generated on April 28, 2026*
