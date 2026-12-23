import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orders_app/shared/api_client.dart';
import 'package:orders_app/shared/status_page.dart';

Future<void> pumpWith(WidgetTester tester, http.Client client) async {
  await tester.pumpWidget(
    MaterialApp(
      home: StatusPage(
        title: 'Carta',
        api: ApiClient(client: client),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows that the API responds', (tester) async {
    await pumpWith(
      tester,
      MockClient((_) async => http.Response('{"status":"ok"}', 200)),
    );
    expect(find.text('API conectada'), findsOneWidget);
  });

  testWidgets('shows that the API is unreachable', (tester) async {
    await pumpWith(
      tester,
      MockClient((_) async => throw http.ClientException('offline')),
    );
    expect(find.text('Sin conexión con la API'), findsOneWidget);
  });
}
