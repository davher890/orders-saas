/// Whether [path] belongs to customers: `/t/{qr_token}`, and `/t` when the token is
/// missing. Everything else belongs to the staff.
bool isCustomerPath(String path) => path == '/t' || path.startsWith('/t/');
