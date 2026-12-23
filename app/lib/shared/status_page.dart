import 'package:material_ui/material_ui.dart';

import 'api_client.dart';

/// Placeholder until the first real screens exist: shows whether the API responds.
class StatusPage extends StatefulWidget {
  const StatusPage({super.key, required this.title, required this.api});

  final String title;
  final ApiClient api;

  @override
  State<StatusPage> createState() => _StatusPageState();
}

class _StatusPageState extends State<StatusPage> {
  late final Future<bool> _healthy = widget.api.isHealthy();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: FutureBuilder<bool>(
          future: _healthy,
          builder: (context, snapshot) => Text(switch (snapshot.data) {
            null => 'Conectando…',
            true => 'API conectada',
            false => 'Sin conexión con la API',
          }),
        ),
      ),
    );
  }
}
