import 'package:material_ui/material_ui.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../models.dart';
import '../../ui/invitation_page.dart';

/// The roles, with what each one can do.
class RoleChoice extends StatelessWidget {
  const RoleChoice({
    super.key,
    required this.value,
    required this.onChanged,
    this.withManager = true,
  });

  /// Only for somebody with an account.
  final bool withManager;

  final StaffRole value;
  final ValueChanged<StaffRole>? onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final role in [
          StaffRole.waiter,
          StaffRole.station,
          if (withManager) StaffRole.manager,
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FocusRing(
              child: MergeSemantics(
                child: Semantics(
                  checked: role == value,
                  inMutuallyExclusiveGroup: true,
                  child: Material(
                    color: role == value
                        ? AppColors.accentSoft
                        : AppColors.paper,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppSizes.radius),
                      side: BorderSide(
                        color: role == value
                            ? AppColors.accent
                            : AppColors.outline,
                        width: role == value ? 2 : 1.5,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onChanged == null ? null : () => onChanged!(role),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              role == value
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(role.label, style: text.titleMedium),
                                  Text(
                                    roleSummary(role),
                                    style: text.bodyMedium,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
