import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

typedef Pin = ({double lat, double lng});

class PlacePicker extends StatefulWidget {
  const PlacePicker({super.key, required this.shop, this.initial});
  final bool shop;
  final Pin? initial;
  @override
  State<PlacePicker> createState() => _PickerState();
}

class _PickerState extends State<PlacePicker> {
  late LatLng? pin = widget.initial == null ? null :
    LatLng(widget.initial!.lat, widget.initial!.lng);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.shop ? 'د دوکان ځای' : 'د سپارلو ځای')),
    body: SafeArea(child: Column(children: [
      const Padding(padding: EdgeInsets.all(12),child: Text('نقشه لویه کړئ او پر دقیق ځای ګوته کېږدئ.')),
      Expanded(child: FlutterMap(
        options: MapOptions(initialCenter: pin ?? const LatLng(34.43,70.45),
          initialZoom: pin == null ? 12 : 16, maxZoom: 18,
          onTap: (_, p) => setState(() => pin = p)),
        children: [
          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: widget.shop ? 'com.qamvio.qamvio_admin' : 'com.qamvio.qamvio_market',
            maxNativeZoom: 18),
          if (pin != null) MarkerLayer(markers: [
            Marker(point: pin!, width: 44,height: 44,alignment: Alignment.topCenter,
              child: const Icon(Icons.location_on, size: 44, color: Colors.red)),
          ]),
          Align(alignment: Alignment.bottomLeft, child: Material(color: Colors.white,
            child: InkWell(onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),
              child: const Text(' © OpenStreetMap contributors ',style: TextStyle(fontSize: 12,color: Colors.black))))),
        ],
      )),
      if (pin != null) Text('${pin!.latitude.toStringAsFixed(6)}, ${pin!.longitude.toStringAsFixed(6)}',
          textDirection: TextDirection.ltr),
      FilledButton.icon(onPressed: pin==null ? null : () =>
          Navigator.pop<Pin>(context, (lat:pin!.latitude,lng:pin!.longitude)),
        icon:const Icon(Icons.check),label:const Text('همدا ځای وټاکئ')),
    ])),
  );
}
