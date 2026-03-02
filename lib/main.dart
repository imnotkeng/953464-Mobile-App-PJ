import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const MaterialApp(
    home: RealWorldRoutingScreen(),
    debugShowCheckedModeBanner: false,
  ));
}

class RealWorldRoutingScreen extends StatefulWidget {
  const RealWorldRoutingScreen({super.key});

  @override
  State<RealWorldRoutingScreen> createState() => _RealWorldRoutingScreenState();
}

class _RealWorldRoutingScreenState extends State<RealWorldRoutingScreen> {
  final MapController _mapController = MapController();
  
  LatLng? startLocation; // พิกัดเรา (GPS)
  LatLng? targetLocation; // พิกัดปลายทาง
  List<LatLng> pathPolylines = []; // เส้นทางถนน
  
  String routeStatus = "กำลังดึงข้อมูล GPS ปัจจุบัน...";
  double routeDistance = 0.0;
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    _getUserLocation();
  }

  // ดึงพิกัด GPS
  Future<void> _getUserLocation() async {
    setState(() => isLoading = true);
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _showError("กรุณาเปิด GPS ของเครื่อง");
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _showError("ไม่ได้รับอนุญาตให้ใช้ GPS");
        return;
      }
    }

    Position position = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
    startLocation = LatLng(position.latitude, position.longitude);
    
    setState(() {
      routeStatus = "แตะค้างที่ใดก็ได้บนแผนที่เพื่อนำทาง";
      isLoading = false;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _mapController.move(startLocation!, 16.0);
    });
  }

  void _showError(String msg) {
    setState(() {
      routeStatus = msg;
      isLoading = false;
    });
  }

  // เลือกปลายทางและเรียก API ทันที
  void _setDestination(LatLng point) {
    setState(() {
      targetLocation = point;
    });
    _fetchRealRoadRoute();
  }

  // ==========================================
  // [หัวใจหลัก] เรียก API ขอเส้นทางถนนจริง (OSRM)
  // ==========================================
  Future<void> _fetchRealRoadRoute() async {
    if (startLocation == null || targetLocation == null) return;
    
    setState(() {
      routeStatus = "กำลังคำนวณเส้นทางจราจร...";
    });

    // รูปแบบ URL ของ OSRM: longitude,latitude
    final start = '${startLocation!.longitude},${startLocation!.latitude}';
    final end = '${targetLocation!.longitude},${targetLocation!.latitude}';
    // geometries=geojson ทำให้เราดึงพิกัดมาวาดได้ง่ายๆ
    final url = Uri.parse('https://router.project-osrm.org/route/v1/driving/$start;$end?overview=full&geometries=geojson');

    try {
      final response = await http.get(url);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        // ดึงพิกัดตามแนวถนนออกมา
        final List coordinates = data['routes'][0]['geometry']['coordinates'];
        final distance = data['routes'][0]['distance']; // ระยะทางเป็นเมตร

        setState(() {
          // แปลง JSON ให้เป็น List ของพิกัดแผนที่ (สลับจาก Lng,Lat เป็น Lat,Lng)
          pathPolylines = coordinates.map((coord) => LatLng(coord[1], coord[0])).toList();
          routeDistance = distance / 1000.0; // แปลงเป็นกิโลเมตร
          routeStatus = "ค้นพบเส้นทางที่เร็วที่สุดแล้ว";
        });
      } else {
        _showError("ไม่สามารถคำนวณเส้นทางได้ (เซิร์ฟเวอร์มีปัญหา)");
      }
    } catch (e) {
      _showError("ไม่มีการเชื่อมต่ออินเทอร์เน็ต");
    }
  }

  // ==========================================
  // UI Build
  // ==========================================
  @override
  Widget build(BuildContext context) {
    if (isLoading || startLocation == null) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 20),
              Text("กำลังค้นหาดาวเทียม GPS...", style: TextStyle(fontSize: 16)),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: startLocation!, 
              initialZoom: 16.0,
              onLongPress: (_, point) => _setDestination(point), // กดค้างเพื่อปักธงนำทาง
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png',
                subdomains: const ['a', 'b', 'c', 'd'],
                userAgentPackageName: 'com.keng.realrouting',
              ),
              
              // วาดเส้นทางถนน
              if (pathPolylines.isNotEmpty)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: pathPolylines,
                      strokeWidth: 8.0,
                      color: Colors.blueAccent,
                      strokeJoin: StrokeJoin.round,
                      strokeCap: StrokeCap.round,
                    ),
                    Polyline(
                      points: pathPolylines,
                      strokeWidth: 4.0,
                      color: Colors.lightBlueAccent,
                      strokeJoin: StrokeJoin.round,
                      strokeCap: StrokeCap.round,
                    ),
                  ],
                ),
              
              // วาดหมุด
              MarkerLayer(
                markers: [
                  Marker(
                    width: 60, height: 60,
                    point: startLocation!,
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 8, spreadRadius: 2)],
                      ),
                      child: const Icon(Icons.my_location, color: Colors.blueAccent, size: 30),
                    ),
                  ),
                  if (targetLocation != null)
                    Marker(
                      width: 60, height: 60,
                      point: targetLocation!,
                      child: const Icon(Icons.location_on, color: Colors.red, size: 50),
                    ),
                ],
              ),
            ],
          ),

          // Top Card
          Positioned(
            top: 50, left: 20, right: 20,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(15),
                boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 10, offset: Offset(0, 5))],
              ),
              child: Row(
                children: [
                  const Icon(Icons.gps_fixed, color: Colors.blue),
                  const SizedBox(width: 15),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text("พิกัดปัจจุบัน", style: TextStyle(color: Colors.blue, fontWeight: FontWeight.bold)),
                        Text("แตะค้างบนแผนที่เพื่อหาเส้นทาง", style: TextStyle(color: Colors.black87, fontSize: 16)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom Sheet Card
          Positioned(
            bottom: 30, left: 20, right: 20,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 15, offset: Offset(0, 10))],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: Text(routeStatus, style: TextStyle(color: routeDistance > 0 ? Colors.green : Colors.red, fontWeight: FontWeight.bold, fontSize: 14))),
                      if (routeDistance > 0)
                        Text("~${routeDistance.toStringAsFixed(1)} km", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                    ],
                  ),
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            _getUserLocation();
                            setState(() { targetLocation = null; pathPolylines.clear(); routeDistance = 0; });
                          },
                          icon: const Icon(Icons.my_location, color: Colors.black),
                          label: const Text("ตำแหน่งฉัน", style: TextStyle(color: Colors.black)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.grey.shade200,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {},
                          icon: const Icon(Icons.directions_car, color: Colors.white),
                          label: const Text("เริ่มเดินทาง", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blueAccent,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                    ],
                  )
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}