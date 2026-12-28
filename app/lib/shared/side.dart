/// Whether [path] belongs to customers: `/t/{qr_token}`, and `/t` when the token is
/// missing. Every other address that reaches the app belongs to the staff.
bool isCustomerPath(String path) => path == '/t' || path.startsWith('/t/');

/// The way in for the staff. On the published web, `/` is the page that presents the
/// product (`web/landing.html`). The app still opens there with `flutter run` and on
/// phones, where it means the same as this.
const staffEntrance = '/entrar';
