# App

Flutter project with two entry points:

- `lib/main.dart`: staff (waiter, kitchen, bar, panel) on Android, iOS and web.
- `lib/main_customer.dart`: customer web, opened from the table QR.

```bash
flutter run -d chrome --web-port 8080 -t lib/main_customer.dart
flutter run -d chrome --web-port 8080
flutter build web -t lib/main_customer.dart -o build/web_customer --dart-define=API_URL=https://...
```
