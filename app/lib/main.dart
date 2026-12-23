import 'package:material_ui/material_ui.dart';

import 'shared/api_client.dart';
import 'shared/status_page.dart';

/// Staff app: waiter, kitchen, bar and merchant panel. Android, iOS and web.
void main() {
  runApp(
    MaterialApp(
      home: StatusPage(title: 'Personal', api: ApiClient()),
    ),
  );
}
