import 'package:material_ui/material_ui.dart';

import '../../../shared/allergens.dart';
import '../../../shared/format.dart';
import '../../../shared/ids.dart';
import '../../../shared/language.dart';
import '../../../shared/photo.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../actions.dart';
import '../../device.dart';
import '../../ui/edit_dialog.dart';
import '../../ui/parts.dart';
import '../manager_controller.dart';
import '../manager_models.dart';
import '../manager_place.dart';
import 'english_dialog.dart';
import 'manager_parts.dart';
import 'order_dialog.dart';
import 'photo_dialog.dart';

/// The longest name of a section, a product or an option.
const maxMenuName = 80;

Future<void> createSection(BuildContext context, ManagerController manager) {
  // One per dialog: trying again never creates another.
  final id = newUuid();
  return editName(
    context,
    title: tr('Crear sección', 'Create section'),
    label: tr('Nombre de la sección', 'Name of the section'),
    help: tr(
      'Por ejemplo, Bebidas, Raciones o Postres.',
      'For example, Drinks, Sharing plates or Desserts.',
    ),
    yes: tr('Crear sección', 'Create section'),
    busy: tr('Creando…', 'Creating…'),
    maxLength: maxMenuName,
    send: (name) => manager.saveSection(id, name),
  ).then((created) {
    if (created) manager.go(ManagerPlace.menu(id));
  });
}

/// The sections, and the products of one of them. Side by side if there is room.
class MenuPage extends StatelessWidget {
  const MenuPage({super.key, required this.manager, required this.device});

  final ManagerController manager;
  final Device device;

  static const _sectionsWidth = 300.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final sideBySide = constraints.maxWidth >= 860 * scale;
      final sectionId = manager.place.sectionId;
      final menu = manager.menu.data;
      if (menu == null || menu.sections.isEmpty) {
        return ManagerScaffold(
          title: tr('Carta', 'Menu'),
          back: _toPanel,
          children: [_loaded((_) => _noSections(context))],
        );
      }
      final section =
          menu.section(sectionId) ??
          (sideBySide ? menu.active.firstOrNull : null);
      if (!sideBySide) {
        return sectionId == null
            ? ManagerScaffold(
                title: tr('Carta', 'Menu'),
                back: _toPanel,
                children: [_loaded((menu) => _sections(context, menu, null))],
              )
            : ManagerScaffold(
                title: section?.name ?? tr('Carta', 'Menu'),
                back: (
                  label: tr('Todas las secciones', 'All the sections'),
                  go: () => manager.go(const ManagerPlace.menu()),
                  always: true,
                ),
                actions: section == null
                    ? const []
                    : _sectionActions(context, section),
                children: [_loaded((_) => _products(context, section))],
              );
      }
      return ManagerScaffold(
        title: tr('Carta', 'Menu'),
        back: _toPanel,
        maxWidth: 1500,
        children: [
          _loaded(
            (menu) => TwoColumns(
              firstWidth: _sectionsWidth * scale,
              gap: 28,
              first: _sections(context, menu, section?.id),
              second: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (section != null) ...[
                    PageHeader(
                      title: section.name,
                      isPage: false,
                      actions: _sectionActions(context, section),
                    ),
                    const SizedBox(height: 14),
                  ],
                  _products(context, section),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  ({String label, VoidCallback go, bool always}) get _toPanel => (
    label: tr('Gestión', 'Manage'),
    go: () => manager.go(ManagerPlace.home),
    always: false,
  );

  Widget _loaded(Widget Function(ManagedMenu menu) builder) => Loaded(
    loader: manager.menu,
    what: tr('la carta', 'the menu'),
    builder: builder,
  );

  Widget _noSections(BuildContext context) => EmptyState(
    icon: Icons.menu_book_outlined,
    title: tr('La carta está vacía', 'The menu is empty'),
    body: tr(
      'Empieza por una sección, como Bebidas, y añade después sus productos.',
      'Start with a section, such as Drinks, and then add its products.',
    ),
    action: FilledButton.icon(
      onPressed: () => createSection(context, manager),
      icon: const Icon(Icons.add),
      label: Text(tr('Crear la primera sección', 'Create the first section')),
    ),
  );

  /// Food and drinks apart. What a section is depends on its products.
  static Map<String, List<MenuSection>> _byKind(List<MenuSection> sections) {
    final groups = <String, List<MenuSection>>{};
    for (final section in sections) {
      final kinds = {for (final product in section.active) product.category};
      final kind = switch (kinds.length) {
        0 => tr('Sin productos', 'No products'),
        1 => kinds.single.label,
        _ => tr('Variado', 'Mixed'),
      };
      (groups[kind] ??= []).add(section);
    }
    return groups;
  }

  Widget _sections(BuildContext context, ManagedMenu menu, String? selected) {
    final active = menu.active;
    final retired = menu.retired;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, MapEntry(key: kind, value: sections)) in _byKind(
          active,
        ).entries.indexed) ...[
          if (index > 0) const SizedBox(height: 18),
          Heading(kind, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Sheet(
            children: [
              for (final section in sections)
                _SectionRow(
                  section: section,
                  selected: section.id == selected,
                  onTap: () => manager.go(ManagerPlace.menu(section.id)),
                ),
            ],
          ),
        ],
        if (active.isEmpty)
          Text(
            tr(
              'No hay ninguna sección en la carta.',
              'There are no sections on the menu.',
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => createSection(context, manager),
              icon: const Icon(Icons.add),
              label: Text(tr('Crear sección', 'Create section')),
            ),
            if (active.length > 1)
              TextButton.icon(
                onPressed: () => editOrder(
                  context,
                  title: tr('Ordenar las secciones', 'Reorder the sections'),
                  read: () => [
                    for (final section
                        in manager.menu.data?.active ?? const <MenuSection>[])
                      (id: section.id, name: section.name),
                  ],
                  save: manager.orderSections,
                ),
                icon: const Icon(Icons.swap_vert),
                label: Text(tr('Ordenar', 'Reorder')),
              ),
            if (menu.withoutEnglish.length case final missing when missing > 0)
              TextButton.icon(
                onPressed: () => translateMissing(context, manager),
                icon: const Icon(Icons.translate),
                label: Text(
                  tr(
                    'Traducir al inglés ($missing)',
                    'Translate into English ($missing)',
                  ),
                ),
              ),
          ],
        ),
        if (retired.isNotEmpty) ...[
          const SizedBox(height: 12),
          RetiredList(
            title: tr('Secciones retiradas', 'Archived sections'),
            rows: [
              for (final section in retired)
                (
                  name: section.name,
                  onRestore: manager.isSectionBusy(section)
                      ? null
                      : () => manager.setSectionActive(section, true),
                ),
            ],
          ),
        ],
      ],
    );
  }

  List<Widget> _sectionActions(BuildContext context, MenuSection section) => [
    // An empty section offers it below, with what it is for.
    if (section.isActive && section.active.isNotEmpty)
      FilledButton.icon(
        onPressed: () => manager.go(ManagerPlace.product(section.id)),
        icon: const Icon(Icons.add),
        label: Text(tr('Crear producto', 'Create product')),
      ),
    if (section.active.length > 1)
      OutlinedButton.icon(
        onPressed: () => editOrder(
          context,
          title: tr('Ordenar ${section.name}', 'Reorder ${section.name}'),
          read: () => [
            for (final product
                in manager.menu.data?.section(section.id)?.active ??
                    const <MenuProduct>[])
              (id: product.id, name: product.name),
          ],
          save: (ids) => manager.orderProducts(section.id, ids),
        ),
        icon: const Icon(Icons.swap_vert),
        label: Text(tr('Ordenar', 'Reorder')),
      ),
    MoreMenu(
      of: section.name,
      enabled: !manager.isSectionBusy(section),
      actions: [
        (
          icon: Icons.edit_outlined,
          label: tr('Cambiar nombre', 'Rename'),
          danger: false,
          run: () => editName(
            context,
            title: tr('Cambiar nombre', 'Rename'),
            label: tr('Nombre de la sección', 'Name of the section'),
            initial: section.name,
            maxLength: maxMenuName,
            send: (name) => manager.saveSection(section.id, name),
          ),
        ),
        (
          icon: Icons.translate,
          label: tr('Nombre en inglés', 'Name in English'),
          danger: false,
          run: () => translateSection(context, manager, section),
        ),
        if (section.isActive)
          (
            icon: Icons.archive_outlined,
            label: tr('Retirar sección', 'Archive section'),
            danger: true,
            run: () => _retireSection(context, section),
          )
        else
          (
            icon: Icons.unarchive_outlined,
            label: tr('Restaurar sección', 'Restore section'),
            danger: false,
            run: () => manager.setSectionActive(section, true),
          ),
      ],
    ),
  ];

  Future<void> _retireSection(BuildContext context, MenuSection section) async {
    final count = section.active.length;
    if (await askFirst(
      context,
      title: tr('¿Retirar ${section.name}?', 'Archive ${section.name}?'),
      body: tr(
        'Los clientes dejarán de verla'
            '${switch (count) {
              0 => '',
              1 => ', con su producto',
              _ => ', con sus $count productos',
            }}. '
            'Puedes restaurarla cuando quieras.',
        'Customers will no longer see it${switch (count) {
          0 => '',
          1 => ', nor its product',
          _ => ', nor its $count products',
        }}. You can restore it whenever you like.',
      ),
      yes: tr('Retirar sección', 'Archive section'),
      danger: true,
    )) {
      if (await manager.setSectionActive(section, false) &&
          manager.place == ManagerPlace.menu(section.id)) {
        manager.go(const ManagerPlace.menu());
      }
    }
  }

  Widget _products(BuildContext context, MenuSection? section) {
    if (section == null) {
      return manager.place.sectionId == null
          ? const SizedBox.shrink()
          : Notice(
              tone: Tone.info,
              icon: Icons.search_off,
              title: tr(
                'Esta sección ya no existe',
                'This section no longer exists',
              ),
              body: tr(
                'Vuelve a la carta para ver cómo está ahora.',
                'Go back to the menu to see how it is now.',
              ),
            );
    }
    final active = section.active;
    final retired = section.retired;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!section.isActive) ...[
          Notice(
            tone: Tone.info,
            icon: Icons.archive_outlined,
            title: tr('Esta sección está retirada', 'This section is archived'),
            body: tr(
              'Los clientes no la ven, ni tampoco sus productos.',
              'Customers cannot see it, nor its products.',
            ),
            actions: [
              OutlinedButton(
                onPressed: manager.isSectionBusy(section)
                    ? null
                    : () => manager.setSectionActive(section, true),
                child: Text(tr('Restaurar sección', 'Restore section')),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (active.isEmpty)
          EmptyState(
            icon: Icons.restaurant_menu,
            title: tr('Sin productos', 'No products'),
            body: tr(
              'Los clientes no verán esta sección hasta que tenga alguno.',
              'Customers will not see this section until it has one.',
            ),
            action: section.isActive
                ? FilledButton.icon(
                    onPressed: () =>
                        manager.go(ManagerPlace.product(section.id)),
                    icon: const Icon(Icons.add),
                    label: Text(
                      tr(
                        'Crear el primer producto',
                        'Create the first product',
                      ),
                    ),
                  )
                : null,
          )
        else
          Sheet(
            children: [
              for (final product in active)
                _ProductRow(
                  key: ValueKey(product.id),
                  product: product,
                  section: section,
                  manager: manager,
                  device: device,
                ),
            ],
          ),
        if (retired.isNotEmpty) ...[
          const SizedBox(height: 12),
          RetiredList(
            title: tr('Productos retirados', 'Archived products'),
            rows: [
              for (final product in retired)
                (
                  name: product.name,
                  onRestore: manager.isProductBusy(product)
                      ? null
                      : () => manager.setProductActive(product, true),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _SectionRow extends StatelessWidget {
  const _SectionRow({
    required this.section,
    required this.selected,
    required this.onTap,
  });

  final MenuSection section;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final count = section.active.length;
    final color = selected ? AppColors.paper : AppColors.ink;
    return FocusRing(
      child: MergeSemantics(
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: selected ? AppColors.ink : AppColors.paper,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            section.name,
                            style: text.titleMedium?.copyWith(color: color),
                          ),
                          Text(
                            switch (count) {
                              0 => tr('Sin productos', 'No products'),
                              1 => tr('1 producto', '1 product'),
                              _ => tr('$count productos', '$count products'),
                            },
                            style: text.bodySmall?.copyWith(
                              color: selected ? color : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ExcludeSemantics(
                      child: Icon(Icons.chevron_right, color: color),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({
    super.key,
    required this.product,
    required this.section,
    required this.manager,
    required this.device,
  });

  final MenuProduct product;
  final MenuSection section;
  final ManagerController manager;
  final Device device;

  Future<void> _retire(BuildContext context) async {
    if (await askFirst(
      context,
      title: tr('¿Retirar ${product.name}?', 'Archive ${product.name}?'),
      body: tr(
        'Los clientes dejarán de verlo. Puedes restaurarlo cuando quieras. Si '
            'solo falta hoy, márcalo como agotado.',
        'Customers will no longer see it. You can restore it whenever you like. If it is only missing today, mark it as sold out.',
      ),
      yes: tr('Retirar producto', 'Archive product'),
      danger: true,
    )) {
      await manager.setProductActive(product, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final busy = manager.isProductBusy(product);
    final blocked = [...product.optionGroups.where((g) => g.blocksOrders)];
    final options = product.optionGroups.length;
    final info = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NameAndPrice(
          name: product.name,
          price: manager.menu.data!.currency.format(product.priceCents),
        ),
        if (product.description case final description?)
          Text(description, style: text.bodyMedium),
        const SizedBox(height: 2),
        Text(
          [
            product.category.label,
            product.station.label,
            product.allergens.isEmpty
                ? tr('Sin alérgenos', 'No allergens')
                : tr(
                    'Alérgenos: ${allergenNames(product.allergens)}',
                    'Allergens: ${allergenNames(product.allergens)}',
                  ),
            if (options > 0)
              options == 1
                  ? tr('1 grupo de opciones', '1 group of options')
                  : tr(
                      '$options grupos de opciones',
                      '$options groups of options',
                    ),
          ].join(' · '),
          style: text.bodySmall,
        ),
        for (final group in blocked)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Tag(
              icon: Icons.warning_amber,
              label: tr(
                'No se puede pedir: en «${group.name}» hay que elegir y '
                    '${group.options.any((option) => option.isAvailable) ? 'no quedan bastantes opciones' : 'todo está agotado'}',
                'It cannot be ordered: a choice is needed in “${group.name}” and ${group.options.any((option) => option.isAvailable) ? 'there are not enough options left' : 'everything is sold out'}',
              ),
              color: AppColors.waiting,
            ),
          ),
      ],
    );
    // Where most people tap first. The button is what screen readers and the keyboard
    // use, so this is not there for them.
    Widget edit(Widget info) => InkWell(
      onTap: () => manager.go(ManagerPlace.product(section.id, product.id)),
      borderRadius: BorderRadius.circular(AppSizes.radius),
      canRequestFocus: false,
      excludeFromSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSizes.touch),
        child: product.photoId == null
            ? info
            : Row(
                spacing: 12,
                children: [
                  ProductPhoto(
                    product.photoId!,
                    key: ValueKey(product.photoId),
                    width: 64,
                    height: 64,
                  ),
                  Expanded(child: info),
                ],
              ),
      ),
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: AvailabilitySwitch(
            name: product.name,
            available: product.isAvailable,
            onChanged: busy
                ? null
                : (value) => manager.setProductAvailable(product, value),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          onPressed: () =>
              manager.go(ManagerPlace.product(section.id, product.id)),
          tooltip: tr('Editar ${product.name}', 'Edit ${product.name}'),
          icon: const Icon(Icons.edit_outlined),
        ),
        MoreMenu(
          of: product.name,
          enabled: !busy,
          actions: [
            if (options > 0)
              (
                icon: Icons.rule,
                label: tr('Opciones agotadas', 'Sold-out options'),
                danger: false,
                run: () => showDialog<void>(
                  context: context,
                  builder: (_) =>
                      _OptionsDialog(manager: manager, productId: product.id),
                ),
              ),
            if (device.canPickPhoto)
              (
                icon: Icons.photo_camera_outlined,
                label: product.photoId == null
                    ? tr('Añadir foto', 'Add photo')
                    : tr('Cambiar foto', 'Change photo'),
                danger: false,
                run: () => editPhoto(context, manager, device, product),
              ),
            (
              icon: Icons.translate,
              label: tr('Textos en inglés', 'Texts in English'),
              danger: false,
              run: () => translateProduct(context, manager, product),
            ),
            (
              icon: Icons.archive_outlined,
              label: tr('Retirar producto', 'Archive product'),
              danger: true,
              run: () => _retire(context),
            ),
          ],
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth >=
            560 * MediaQuery.textScalerOf(context).scale(1);
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
          child: wide
              ? Row(
                  children: [
                    Expanded(child: edit(info)),
                    const SizedBox(width: 20),
                    controls,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: edit(info),
                    ),
                    const SizedBox(height: 4),
                    controls,
                  ],
                ),
        );
      },
    );
  }
}

/// Whether customers can order something. It is saved when tapped.
class AvailabilitySwitch extends StatelessWidget {
  const AvailabilitySwitch({
    super.key,
    required this.name,
    required this.available,
    required this.onChanged,
  });

  final String name;
  final bool available;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => FocusRing(
    child: MergeSemantics(
      child: Semantics(
        toggled: available,
        label: '$name:',
        child: InkWell(
          onTap: onChanged == null ? null : () => onChanged!(!available),
          borderRadius: BorderRadius.circular(AppSizes.radius),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSizes.touch),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: ExcludeFocus(
                    child: IgnorePointer(
                      child: Switch(value: available, onChanged: (_) {}),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    onChanged == null
                        ? tr('Cambiando…', 'Changing…')
                        : available
                        ? tr('Disponible', 'Available')
                        : tr('Agotado', 'Sold out'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: available || onChanged == null
                          ? AppColors.ink
                          : AppColors.danger,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The options of a product that have run out.
class _OptionsDialog extends StatelessWidget {
  const _OptionsDialog({required this.manager, required this.productId});

  final ManagerController manager;
  final String productId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: manager,
    builder: (context, _) {
      final product = manager.menu.data?.product(productId)?.$2;
      final text = Theme.of(context).textTheme;
      return AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.all(16),
        title: Text(
          tr(
            'Opciones de ${product?.name ?? ''}',
            'Options of ${product?.name ?? ''}',
          ),
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'Los cambios se guardan al momento.',
                  'Changes are saved straight away.',
                ),
              ),
              for (final group
                  in product?.optionGroups ?? const <OptionGroup>[]) ...[
                const SizedBox(height: 18),
                Heading(group.name, style: text.titleMedium),
                Text(
                  choiceRule(group.minChoices, group.maxChoices),
                  style: text.bodySmall,
                ),
                for (final option in group.options)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(option.name),
                      AvailabilitySwitch(
                        name: option.name,
                        available: option.isAvailable,
                        onChanged: manager.isOptionBusy(option)
                            ? null
                            : (value) =>
                                  manager.setOptionAvailable(option, value),
                      ),
                    ],
                  ),
                if (group.blocksOrders)
                  Tag(
                    icon: Icons.warning_amber,
                    label: tr(
                      'Así no se puede pedir este producto',
                      'The product cannot be ordered like this',
                    ),
                    color: AppColors.waiting,
                  ),
              ],
              if (manager.actions.notice case final notice?
                  when notice.kind == NoticeKind.problem) ...[
                const SizedBox(height: 16),
                Notice(
                  tone: Tone.waiting,
                  icon: Icons.cloud_off,
                  title: notice.title.shown,
                  body: notice.body?.shown,
                ),
              ],
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Cerrar', 'Close')),
          ),
        ],
      );
    },
  );
}
