import 'package:material_ui/material_ui.dart';

import 'shared/api_client.dart';
import 'shared/status_page.dart';

/// Customer web, opened from the table QR. Built apart from the staff app so
/// that customers never download staff code.
void main() {
  runApp(
    MaterialApp(
      home: StatusPage(title: 'Carta', api: ApiClient()),
    ),
  );
}
