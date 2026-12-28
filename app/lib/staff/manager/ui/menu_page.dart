import 'package:material_ui/material_ui.dart';

import '../../../shared/allergens.dart';
import '../../../shared/format.dart';
import '../../../shared/ids.dart';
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
    title: 'Crear sección',
    label: 'Nombre de la sección',
    help: 'Por ejemplo, Bebidas, Raciones o Postres.',
    yes: 'Crear sección',
    busy: 'Creando…',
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
          title: 'Carta',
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
                title: 'Carta',
                back: _toPanel,
                children: [_loaded((menu) => _sections(context, menu, null))],
              )
            : ManagerScaffold(
                title: section?.name ?? 'Carta',
                back: (
                  label: 'Todas las secciones',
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
        title: 'Carta',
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
    label: 'Gestión',
    go: () => manager.go(ManagerPlace.home),
    always: false,
  );

  Widget _loaded(Widget Function(ManagedMenu menu) builder) =>
      Loaded(loader: manager.menu, what: 'la carta', builder: builder);

  Widget _noSections(BuildContext context) => EmptyState(
    icon: Icons.menu_book_outlined,
    title: 'La carta está vacía',
    body:
        'Empieza por una sección, como Bebidas, y añade después sus productos.',
    action: FilledButton.icon(
      onPressed: () => createSection(context, manager),
      icon: const Icon(Icons.add),
      label: const Text('Crear la primera sección'),
    ),
  );

  /// Food and drinks apart. What a section is depends on its products.
  static Map<String, List<MenuSection>> _byKind(List<MenuSection> sections) {
    final groups = <String, List<MenuSection>>{};
    for (final section in sections) {
      final kinds = {for (final product in section.active) product.category};
      final kind = switch (kinds.length) {
        0 => 'Sin productos',
        1 => kinds.single.label,
        _ => 'Variado',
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
        if (active.isEmpty) const Text('No hay ninguna sección en la carta.'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => createSection(context, manager),
              icon: const Icon(Icons.add),
              label: const Text('Crear sección'),
            ),
            if (active.length > 1)
              TextButton.icon(
                onPressed: () => editOrder(
                  context,
                  title: 'Ordenar las secciones',
                  read: () => [
                    for (final section
                        in manager.menu.data?.active ?? const <MenuSection>[])
                      (id: section.id, name: section.name),
                  ],
                  save: manager.orderSections,
                ),
                icon: const Icon(Icons.swap_vert),
                label: const Text('Ordenar'),
              ),
            if (menu.withoutEnglish.length case final missing when missing > 0)
              TextButton.icon(
                onPressed: () => translateMissing(context, manager),
                icon: const Icon(Icons.translate),
                label: Text('Traducir al inglés ($missing)'),
              ),
          ],
        ),
        if (retired.isNotEmpty) ...[
          const SizedBox(height: 12),
          RetiredList(
            title: 'Secciones retiradas',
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
        label: const Text('Crear producto'),
      ),
    if (section.active.length > 1)
      OutlinedButton.icon(
        onPressed: () => editOrder(
          context,
          title: 'Ordenar ${section.name}',
          read: () => [
            for (final product
                in manager.menu.data?.section(section.id)?.active ??
                    const <MenuProduct>[])
              (id: product.id, name: product.name),
          ],
          save: (ids) => manager.orderProducts(section.id, ids),
        ),
        icon: const Icon(Icons.swap_vert),
        label: const Text('Ordenar'),
      ),
    MoreMenu(
      of: section.name,
      enabled: !manager.isSectionBusy(section),
      actions: [
        (
          icon: Icons.edit_outlined,
          label: 'Cambiar nombre',
          danger: false,
          run: () => editName(
            context,
            title: 'Cambiar nombre',
            label: 'Nombre de la sección',
            initial: section.name,
            maxLength: maxMenuName,
            send: (name) => manager.saveSection(section.id, name),
          ),
        ),
        (
          icon: Icons.translate,
          label: 'Nombre en inglés',
          danger: false,
          run: () => translateSection(context, manager, section),
        ),
        if (section.isActive)
          (
            icon: Icons.archive_outlined,
            label: 'Retirar sección',
            danger: true,
            run: () => _retireSection(context, section),
          )
        else
          (
            icon: Icons.unarchive_outlined,
            label: 'Restaurar sección',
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
      title: '¿Retirar ${section.name}?',
      body:
          'Los clientes dejarán de verla'
          '${switch (count) {
            0 => '',
            1 => ', con su producto',
            _ => ', con sus $count productos',
          }}. '
          'Puedes restaurarla cuando quieras.',
      yes: 'Retirar sección',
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
          : const Notice(
              tone: Tone.info,
              icon: Icons.search_off,
              title: 'Esta sección ya no existe',
              body: 'Vuelve a la carta para ver cómo está ahora.',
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
            title: 'Esta sección está retirada',
            body: 'Los clientes no la ven, ni tampoco sus productos.',
            actions: [
              OutlinedButton(
                onPressed: manager.isSectionBusy(section)
                    ? null
                    : () => manager.setSectionActive(section, true),
                child: const Text('Restaurar sección'),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        if (active.isEmpty)
          EmptyState(
            icon: Icons.restaurant_menu,
            title: 'Sin productos',
            body: 'Los clientes no verán esta sección hasta que tenga alguno.',
            action: section.isActive
                ? FilledButton.icon(
                    onPressed: () =>
                        manager.go(ManagerPlace.product(section.id)),
                    icon: const Icon(Icons.add),
                    label: const Text('Crear el primer producto'),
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
            title: 'Productos retirados',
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
                              0 => 'Sin productos',
                              1 => '1 producto',
                              _ => '$count productos',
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
      title: '¿Retirar ${product.name}?',
      body:
          'Los clientes dejarán de verlo. Puedes restaurarlo cuando quieras. Si '
          'solo falta hoy, márcalo como agotado.',
      yes: 'Retirar producto',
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
                ? 'Sin alérgenos'
                : 'Alérgenos: ${allergenNames(product.allergens)}',
            if (options > 0)
              options == 1
                  ? '1 grupo de opciones'
                  : '$options grupos de opciones',
          ].join(' · '),
          style: text.bodySmall,
        ),
        for (final group in blocked)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Tag(
              icon: Icons.warning_amber,
              label:
                  'No se puede pedir: en «${group.name}» hay que elegir y '
                  '${group.options.any((option) => option.isAvailable) ? 'no quedan bastantes opciones' : 'todo está agotado'}',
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
          tooltip: 'Editar ${product.name}',
          icon: const Icon(Icons.edit_outlined),
        ),
        MoreMenu(
          of: product.name,
          enabled: !busy,
          actions: [
            if (options > 0)
              (
                icon: Icons.rule,
                label: 'Opciones agotadas',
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
                label: product.photoId == null ? 'Añadir foto' : 'Cambiar foto',
                danger: false,
                run: () => editPhoto(context, manager, device, product),
              ),
            (
              icon: Icons.translate,
              label: 'Textos en inglés',
              danger: false,
              run: () => translateProduct(context, manager, product),
            ),
            (
              icon: Icons.archive_outlined,
              label: 'Retirar producto',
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
                        ? 'Cambiando…'
                        : available
                        ? 'Disponible'
                        : 'Agotado',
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
        title: Text('Opciones de ${product?.name ?? ''}'),
        content: SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Los cambios se guardan al momento.'),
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
                  const Tag(
                    icon: Icons.warning_amber,
                    label: 'Así no se puede pedir este producto',
                    color: AppColors.waiting,
                  ),
              ],
              if (manager.actions.notice case final notice?
                  when notice.kind == NoticeKind.problem) ...[
                const SizedBox(height: 16),
                Notice(
                  tone: Tone.waiting,
                  icon: Icons.cloud_off,
                  title: notice.title,
                  body: notice.body,
                ),
              ],
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ],
      );
    },
  );
}
