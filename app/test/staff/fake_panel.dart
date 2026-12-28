import 'dart:convert';

import 'package:http/http.dart' as http;

import 'support.dart';

typedef Row = Map<String, Object?>;

/// The part of the API that manages a venue. It keeps what it is told.
class FakePanel {
  String? reviewUrl;

  /// Null as an API from before there were several.
  String? currency;
  List<Row> tables = [];
  List<Row> sections = [];
  List<Row> staff = [
    personJson('me', 'Ana', role: 'manager', me: true, onShift: true),
  ];
  List<Row> invitations = [];
  List<Row> active = [];

  /// The pages, by the cursor that asks for them.
  Map<String?, ({List<Row> sessions, String? next})> history = {};
  int _made = 0;

  /// By venue.
  Map<String, Row> stats = {};

  /// Whether products are saved but the answer never arrives.
  bool losesSaves = false;

  Iterable<Row> get products =>
      sections.expand((section) => section['products']! as List<Row>);
  Row product(String id) => products.firstWhere((p) => p['id'] == id);

  static void _reorder(List<Row> rows, List<Object?> ids) {
    int place(Row row) {
      final index = ids.indexOf(row['id']);
      return index < 0 ? ids.length : index;
    }

    rows.sort((a, b) => place(a).compareTo(place(b)));
  }

  http.Response answer(String route, http.Request request) {
    final [method, path] = route.split(' ');
    final parts = path.split('/').sublist(2);
    final body = request.body.isEmpty
        ? <String, Object?>{}
        : jsonDecode(request.body) as Row;
    final done = http.Response('', 204);
    switch ((method, parts)) {
      case ('GET', ['merchant']):
        return json({
          'name': 'Bar',
          'google_review_url': reviewUrl,
          'currency': ?currency,
        });
      case ('PUT', ['merchant', 'review-url']):
        reviewUrl = body['google_review_url'] as String?;
        return json(body);
      case ('PUT', ['merchant', 'currency']):
        if (tables.any((table) => table['session_status'] != null)) {
          return apiError(409, 'tables_open');
        }
        currency = body['currency'] as String?;
        return json(body);
      case ('PUT', ['merchant']):
        return json({'id': 'm1', 'name': body['name']});

      case ('GET', ['tables']):
        return json({'tables': tables});
      case ('POST', ['tables']):
        final created = <Row>[], existing = <Object?>[];
        for (final label in body['labels']! as List) {
          tables.any((t) => t['label'] == label && t['is_active'] == true)
              ? existing.add(label)
              : created.add(
                  managedTableJson('new-${_made++}', label as String),
                );
        }
        tables = [...tables, ...created];
        return json({'created': created, 'existing': existing});
      case ('PUT', ['tables', final id]):
        return _table(id, {'label': body['label']});
      case ('POST', ['tables', final id, 'renew-qr']):
        return _table(id, {'qr_token': 'renewed-$id'});
      case ('POST', ['tables', final id, final action]):
        return _table(id, {'is_active': action == 'restore'});

      case ('GET', ['menu']):
        return json({'currency': ?currency, 'sections': sections});
      case ('PUT', ['sections', 'order']):
        _reorder(sections, body['ids']! as List);
        return done;
      case ('PUT', ['sections', final id, 'products', 'order']):
        final section = sections.firstWhere((s) => s['id'] == id);
        _reorder(section['products']! as List<Row>, body['ids']! as List);
        return done;
      case ('PUT', ['sections', final id]):
        final known = sections.where((s) => s['id'] == id).firstOrNull;
        if (known == null) {
          sections = [...sections, sectionJson(id, body['name']! as String)];
        } else {
          known['name'] = body['name'];
        }
        return json({'id': id});
      case ('POST', ['sections', final id, final action]):
        sections.firstWhere((s) => s['id'] == id)['is_active'] =
            action == 'restore';
        return json({'id': id});

      case ('PUT', ['products', final id, 'availability']):
        product(id)['is_available'] = body['is_available'];
        return done;
      case ('POST', ['products', final id, final action]):
        product(id)['is_active'] = action == 'restore';
        return json({'id': id});
      case ('PUT', ['products', final id, 'photo']):
        product(id)['photo_id'] = body['id'];
        return json({'photo_id': body['id']});
      case ('DELETE', ['products', final id, 'photo']):
        product(id)['photo_id'] = null;
        return done;
      case ('PUT', ['products', final id, 'english']):
        final saved = product(id);
        saved['name_en'] = body['name_en'];
        saved['description_en'] = body['description_en'];
        final names = {
          for (final key in ['option_groups', 'options'])
            for (final row in body[key]! as List) row['id']: row['name_en'],
        };
        for (final group in saved['option_groups']! as List<Row>) {
          group['name_en'] = names[group['id']];
          for (final option in group['options']! as List<Row>) {
            option['name_en'] = names[option['id']];
          }
        }
        return json({'id': id});
      case ('PUT', ['sections', final id, 'english']):
        sections.firstWhere((s) => s['id'] == id)['name_en'] = body['name_en'];
        return json({'id': id});
      case ('PUT', ['products', final id]):
        final answer = _saveProduct(id, body);
        return losesSaves ? offline() : answer;
      case ('PUT', ['options', final id, 'availability']):
        for (final product in products) {
          for (final group in product['option_groups']! as List<Row>) {
            for (final option in group['options']! as List<Row>) {
              if (option['id'] == id) {
                option['is_available'] = body['is_available'];
              }
            }
          }
        }
        return done;

      case ('GET', ['staff']):
        return json({'staff': staff});
      case ('POST', ['staff']):
        final person = personJson(
          body['id']! as String,
          body['name']! as String,
          role: body['role']! as String,
          access: 'none',
        );
        staff = [...staff.where((p) => p['id'] != person['id']), person];
        return json(person);
      case ('POST', ['staff', final id, 'access']):
        staff.firstWhere((p) => p['id'] == id)['access'] = 'pending';
        return json({
          'code': 'code-$id-0123456789',
          'expires_at': at(-24 * 60),
        });
      case ('PUT', ['staff', final id]):
        return json(staff.firstWhere((p) => p['id'] == id)..addAll(body));

      case ('GET', ['invitations']):
        return json({'invitations': invitations});
      case ('POST', ['invitations']):
        final id = 'invitation-${_made++}';
        final role = body['role']! as String;
        invitations = [...invitations, invitationJson(id, role)];
        return json({
          'id': id,
          'role': role,
          'token': 'secret-$id',
          'expires_at': at(-7 * 24 * 60),
        });
      case ('DELETE', ['invitations', final id]):
        invitations = [...invitations.where((i) => i['id'] != id)];
        return done;

      case ('GET', ['stats']):
        return json(stats[request.headers['X-Merchant-Id']] ?? statsJson());

      case ('GET', ['orders', 'active']):
        return json({
          'server_time': at(0),
          'currency': ?currency,
          'sessions': active,
        });
      case ('GET', ['orders', 'history']):
        final page = history[request.url.queryParameters['cursor']];
        return json({
          'currency': ?currency,
          'sessions': page?.sessions ?? <Row>[],
          'next_cursor': page?.next,
        });
    }
    return apiError(404, 'not_found');
  }

  http.Response _table(String id, Row change) =>
      json(tables.firstWhere((t) => t['id'] == id)..addAll(change));

  /// As the API does it, including that creating it twice changes nothing.
  http.Response _saveProduct(String id, Row body) {
    if ((body['currency'] ?? 'EUR') != (currency ?? 'EUR')) {
      return apiError(409, 'currency_changed');
    }
    final known = products.where((p) => p['id'] == id).firstOrNull;
    if (known == null && body['version'] != null) {
      return apiError(404, 'product_not_found');
    }
    if (known != null && body['version'] == null) {
      return json({'id': id, 'version': known['version']});
    }
    if (known != null && known['version'] != body['version']) {
      return apiError(409, 'product_changed');
    }
    final version = (known?['version'] as int? ?? 0) + 1;
    final saved = <String, Object?>{
      ...body,
      'id': id,
      'version': version,
      'is_available': known?['is_available'] ?? true,
      'is_active': true,
      'option_groups': <Row>[
        for (final group in (body['option_groups']! as List).cast<Row>())
          {
            ...group,
            'options': <Row>[
              for (final option in (group['options']! as List).cast<Row>())
                {...option, 'is_available': true},
            ],
          },
      ],
    }..removeWhere((key, _) => key == 'section_id' || key == 'currency');
    for (final section in sections) {
      final products = section['products']! as List<Row>;
      final index = products.indexWhere((p) => p['id'] == id);
      if (section['id'] == body['section_id']) {
        index < 0 ? products.add(saved) : products[index] = saved;
      } else if (index >= 0) {
        products.removeAt(index);
      }
    }
    return json({'id': id, 'version': version});
  }
}

Row managedTableJson(
  String id,
  String label, {
  bool active = true,
  String? status,
}) => {
  'id': id,
  'label': label,
  'qr_token': 'token-$id',
  'is_active': active,
  'session_status': status,
};

Row sectionJson(
  String id,
  String name, {
  bool active = true,
  List<Row>? products,
}) => {
  'id': id,
  'name': name,
  'is_active': active,
  'products': products ?? <Row>[],
};

Row productJson(
  String id,
  String name, {
  int version = 3,
  int price = 150,
  bool active = true,
  bool available = true,
  List<Row>? groups,
}) => {
  'id': id,
  'version': version,
  'name': name,
  'description': null,
  'category': 'drink',
  'station': 'bar',
  'price_cents': price,
  'allergens': <String>[],
  'is_available': available,
  'is_active': active,
  'option_groups': groups ?? <Row>[],
};

/// `Tipo`, where one has to be chosen.
Row groupJson({bool available = true}) => {
  'id': 'g1',
  'name': 'Tipo',
  'min_choices': 1,
  'max_choices': 1,
  'options': <Row>[
    for (final (id, name) in [('o1', 'Solo'), ('o2', 'Con leche')])
      {
        'id': id,
        'name': name,
        'price_delta_cents': id == 'o2' ? 20 : 0,
        'allergens': id == 'o2' ? ['milk'] : <String>[],
        'is_available': available,
      },
  ],
};

Row personJson(
  String id,
  String? name, {
  String role = 'waiter',
  bool active = true,
  bool onShift = false,
  bool me = false,
  int tasks = 0,
  String? access,
}) => {
  'access': access,
  'id': id,
  'name': name,
  'role': role,
  'is_active': active,
  'on_shift_since': onShift ? at(60) : null,
  'claimed_tasks': tasks,
  'me': me,
};

Row invitationJson(String id, String role) => {
  'id': id,
  'role': role,
  'created_at': at(10),
  'expires_at': at(-7 * 24 * 60),
  'created_by_name': 'Ana',
};

Row orderSessionJson(
  String id,
  String table, {
  String status = 'closed',
  bool rejected = false,
}) {
  final confirmed = !rejected && status != 'pending';
  return {
    'id': id,
    'status': status,
    'table_label': table,
    'created_at': at(90),
    'confirmed_at': confirmed ? at(88) : null,
    'confirmed_by_name': confirmed ? 'Marta' : null,
    'closed_at': status == 'closed' ? at(10) : null,
    'closed_by_name': status == 'closed' ? 'Luis' : null,
    'rejected': rejected,
    'total_cents': rejected ? 0 : 340,
    'items': [
      {
        'id': '$id-1',
        'order_id': '$id-order',
        'ordered_at': at(90),
        'served_at': confirmed ? at(70) : null,
        'name': 'Café',
        'station': 'bar',
        'quantity': 2,
        'unit_price_cents': 150,
        'status': rejected
            ? 'cancelled'
            : confirmed
            ? 'served'
            : 'pending',
        'notes': 'Muy caliente',
        'options': [
          {'group_name': 'Tipo', 'name': 'Con leche', 'price_delta_cents': 20},
        ],
      },
    ],
  };
}

Row statsJson({
  int sales = 0,
  int tables = 0,
  Row? now,
  int weekAgo = 0,
  String? currency,
}) => {
  'currency': ?currency,
  'tables': tables,
  'rejected_tables': tables == 0 ? 0 : 1,
  'sales_cents': sales,
  'units': tables * 4,
  'cancelled_units': tables == 0 ? 0 : 2,
  'confirm_seconds': tables == 0 ? null : 45,
  'kitchen_seconds': tables == 0 ? null : 840,
  'bar_seconds': tables == 0 ? null : 260,
  'hours': [
    if (sales > 0) ...[
      {'hour': 13, 'sales_cents': sales ~/ 4},
      {'hour': 15, 'sales_cents': sales - sales ~/ 4},
    ],
  ],
  'top_products': [
    if (sales > 0)
      {
        'name': 'Bocadillo de calamares con alioli',
        'quantity': 14,
        'sales_cents': 9800,
      },
  ],
  'week_ago': {'tables': 1, 'sales_cents': weekAgo},
  'now': now,
};

Row nowJson({int onShift = 2, int late = 0}) => {
  'tables': 3,
  'unconfirmed': 1,
  'sales_cents': 5400,
  'on_shift': onShift,
  'late_tasks': late,
};
