import 'package:material_ui/material_ui.dart';

import 'api_client.dart';
import 'theme.dart';

/// The photo of a product, cut to fill its place. It is only an ornament: whoever
/// cannot see it has the name beside it, and if it does not arrive nothing is said.
class ProductPhoto extends StatefulWidget {
  const ProductPhoto(
    this.id, {
    super.key,
    required this.width,
    required this.height,
  });

  final String id;
  final double width;
  final double height;

  @override
  State<ProductPhoto> createState() => _ProductPhotoState();
}

/// Asks for the photo only when it is about to be seen. The whole menu is built at
/// once, and with a weak signal all of its photos would delay everything else.
class _ProductPhotoState extends State<ProductPhoto> {
  ScrollPosition? _scroll;
  bool _near = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_near) return;
    _scroll?.removeListener(_look);
    _scroll = Scrollable.maybeOf(context)?.position?..addListener(_look);
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void dispose() {
    _scroll?.removeListener(_look);
    super.dispose();
  }

  void _look() {
    if (_near || !mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final screen = MediaQuery.sizeOf(context).height;
    if (top > screen * 1.5 || top + widget.height < -screen / 2) return;
    _scroll?.removeListener(_look);
    setState(() => _near = true);
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppSizes.radius),
      child: ColoredBox(
        color: AppColors.line,
        child: SizedBox(
          width: widget.width,
          height: widget.height,
          child: _near
              ? Image.network(
                  '$apiUrl/v1/photos/${widget.id}',
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.image_not_supported_outlined,
                    color: AppColors.inkSoft,
                  ),
                )
              : null,
        ),
      ),
    ),
  );
}
