import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../l10n/tr.dart';
import 'kimage.dart';
import 'tap.dart';

/// The picture of a dish on a menu: a small rounded square that opens larger when pressed. Until it has loaded, or if it
/// cannot, a pale square with a plate stands in its place.
class DishPicture extends StatelessWidget {
  final String url, name;
  const DishPicture({super.key, required this.url, required this.name});

  static const size = 72.0;

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    Widget blank(BuildContext _) => ColoredBox(color: c.soft, child: const Center(child: Text('🍽️', style: TextStyle(fontSize: 24))));
    return Tap(
      onTap: () => showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          clipBehavior: Clip.antiAlias,
          insetPadding: const EdgeInsets.all(24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          child: GestureDetector(
            onTap: () => Navigator.pop(ctx),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // square, and smaller when the screen is short (a phone on its side)
              Flexible(child: AspectRatio(aspectRatio: 1, child: KImage(url, fit: BoxFit.cover, cacheWidth: 1000, placeholder: blank, error: blank))),
              Padding(padding: const EdgeInsets.all(16), child: Text(name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.text))),
            ]),
          ),
        ),
      ),
      label: tr('Picture of {name}', args: {'name': name}),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(width: size, height: size, child: KImage(url, fit: BoxFit.cover, cacheWidth: 240, placeholder: blank, error: blank)),
      ),
    );
  }
}
