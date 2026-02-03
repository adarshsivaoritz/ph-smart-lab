import 'dart:convert';
import 'dart:html' as html;

import 'package:flutter/material.dart';
import 'package:flutter_web_bluetooth/flutter_web_bluetooth.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: BleHomePage(),
    );
  }
}

class BleHomePage extends StatefulWidget {
  const BleHomePage({super.key});

  @override
  State<BleHomePage> createState() => _BleHomePageState();
}

class _BleHomePageState extends State<BleHomePage> {
  BluetoothDevice? device;
  BluetoothCharacteristic? notifyChar;

  // Display values
  String displayedPH = "--";
  String displayedMV = "--";
  String trendArrow = "→";
  double lastMV = 0.0;

  // Nordic UART Service UUIDs (lowercase)
  final String uartService = "6e400001-b5a3-f393-e0a9-e50e24dcca9e";
  final String uartTx = "6e400003-b5a3-f393-e0a9-e50e24dcca9e";

  // Logging
  bool isLogging = false;
  final List<String> csvRows = ["ts,mV,pH"];
  int rxCount = 0;

  // If your ESP32 sends every 500 ms, logEveryN=1 logs every sample (2 rows/sec).
  // Set to 2 to log ~1 row/sec.
  int logEveryN = 1;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5FA),
      appBar: AppBar(
        title: const Text("pH Smart Lab"),
        backgroundColor: Colors.blue,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            children: [
              const SizedBox(height: 20),

              // Scan button
              ElevatedButton(
                onPressed: scanAndConnect,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue.shade600,
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(30),
                  ),
                ),
                child: const Text(
                  "Scan & Connect",
                  style: TextStyle(fontSize: 18, color: Colors.white),
                ),
              ),

              const SizedBox(height: 12),

              // Logging controls
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton(
                    onPressed: startLogging,
                    child: const Text("Start Log"),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    onPressed: stopLogging,
                    child: const Text("Stop Log"),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    onPressed: downloadCsv,
                    child: const Text("Download CSV"),
                  ),
                ],
              ),

              const SizedBox(height: 10),

              Text(
                "Device: ${device?.name ?? "None"}",
                style: const TextStyle(fontSize: 16, color: Colors.black54),
              ),

              const SizedBox(height: 6),

              Text(
                "Logging: ${isLogging ? "ON" : "OFF"} | Rows: ${csvRows.length - 1}",
                style: const TextStyle(fontSize: 14, color: Colors.black54),
              ),

              const SizedBox(height: 24),

              // pH card
              Card(
                elevation: 6,
                color: const Color(0xFFE8F3FF),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: SizedBox(
                  width: 260,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Column(
                      children: [
                        Text(
                          "pH",
                          style: TextStyle(
                            fontSize: 20,
                            color: Colors.grey.shade700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          displayedPH,
                          style: const TextStyle(
                            fontSize: 72,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // mV card
              Card(
                elevation: 6,
                color: const Color(0xFFFFF2E5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: SizedBox(
                  width: 260,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 22),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          "$displayedMV mV",
                          style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          trendArrow,
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                            color: trendArrow == "↑"
                                ? Colors.green
                                : trendArrow == "↓"
                                    ? Colors.red
                                    : Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // Logo
              Image.asset(
                'assets/napier_logo.png',
                height: 80,
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  // --------------------------------------------------
  // BLE logic
  // --------------------------------------------------
  Future<void> scanAndConnect() async {
    try {
      final req = RequestOptionsBuilder([
        RequestFilterBuilder(services: [uartService]),
      ]);

      final d = await FlutterWebBluetooth.instance.requestDevice(req);
      device = d;
      setState(() {});

      await device!.connect();

      final services = await device!.discoverServices();
      final service = services.firstWhere((s) => s.uuid == uartService);

      final chars = await service.getCharacteristics();
      notifyChar = chars.firstWhere((c) => c.uuid == uartTx);

      await notifyChar!.startNotifications();

      notifyChar!.value.listen((byteData) {
        final bytes = byteData.buffer.asUint8List();
        final text = String.fromCharCodes(bytes).trim();
        _processIncoming(text);
      });
    } catch (e) {
      debugPrint("BLE error: $e");
    }
  }

  // expects "mV,pH"
  void _processIncoming(String text) {
    final parts = text.split(",");
    if (parts.length != 2) return;

    final mv = double.tryParse(parts[0].trim()) ?? lastMV;
    final ph = parts[1].trim();

    if (mv > lastMV) {
      trendArrow = "↑";
    } else if (mv < lastMV) {
      trendArrow = "↓";
    } else {
      trendArrow = "→";
    }
    lastMV = mv;

    if (isLogging) {
      rxCount++;
      if ((rxCount % logEveryN) == 0) {
        final ts = DateTime.now().toUtc().toIso8601String();
        csvRows.add("$ts,${mv.toStringAsFixed(5)},$ph");
      }
    }

    setState(() {
      displayedMV = mv.toStringAsFixed(5);
      displayedPH = ph;
    });
  }

  // --------------------------------------------------
  // Logging controls
  // --------------------------------------------------
  void startLogging() {
    setState(() {
      csvRows
        ..clear()
        ..add("ts,mV,pH");
      rxCount = 0;
      isLogging = true;
    });
  }

  void stopLogging() => setState(() => isLogging = false);

  void downloadCsv() {
    final csv = csvRows.join("\n");
    final bytes = utf8.encode(csv);
    final blob = html.Blob([bytes], 'text/csv;charset=utf-8;');

    final url = html.Url.createObjectUrlFromBlob(blob);
    final ts = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
    final filename = "ph_smart_lab_$ts.csv";

    html.AnchorElement(href: url)
      ..setAttribute("download", filename)
      ..click();

    html.Url.revokeObjectUrl(url);
  }
}
