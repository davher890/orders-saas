import 'start_phone.dart' if (dart.library.js_interop) 'start_web.dart';

/// The only entry point. On the web, the address says whether it is for a customer
/// or for the staff. Android and iOS only have the staff app.
void main() => start();
