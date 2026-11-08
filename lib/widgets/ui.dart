import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Fondo con un resplandor de brasa en la esquina superior.
class EmberBackground extends StatelessWidget {
  const EmberBackground({super.key, required this.child, this.color = C.ember, this.intensity = 1});
  final Widget child;
  final Color color;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned(
        top: -180,
        right: -140,
        child: IgnorePointer(
          child: Container(
            width: 460,
            height: 460,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [
                color.withValues(alpha: 0.32 * intensity),
                color.withValues(alpha: 0.08 * intensity),
                Colors.transparent,
              ], stops: const [0, 0.45, 1]),
            ),
          ),
        ),
      ),
      Positioned(
        top: -60,
        left: -160,
        child: IgnorePointer(
          child: Container(
            width: 320,
            height: 320,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [
                C.crimson.withValues(alpha: 0.12 * intensity),
                Colors.transparent,
              ]),
            ),
          ),
        ),
      ),
      child,
    ]);
  }
}

/// Icono pintado con el degradado de fuego.
class FireIcon extends StatelessWidget {
  const FireIcon(this.icon, {super.key, this.size = 24, this.gradient = C.fire});
  final IconData icon;
  final double size;
  final Gradient gradient;

  @override
  Widget build(BuildContext context) => ShaderMask(
        shaderCallback: (r) => gradient.createShader(r),
        blendMode: BlendMode.srcIn,
        child: Icon(icon, size: size, color: Colors.white),
      );
}

/// Cuadradito redondeado con el icono de un servicio.
class SvcBadge extends StatelessWidget {
  const SvcBadge(this.svc, {super.key, this.size = 40});
  final Svc svc;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: svc.color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(size * 0.32),
          border: Border.all(color: svc.color.withValues(alpha: 0.25)),
        ),
        child: Icon(svc.icon, color: svc.color, size: size * 0.55),
      );
}

/// Título de AppBar para pantallas de un servicio.
class SvcTitle extends StatelessWidget {
  const SvcTitle(this.svc, {super.key, this.title, this.subtitle});
  final Svc svc;
  final String? title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Row(children: [
        SvcBadge(svc, size: 34),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title ?? svc.label, overflow: TextOverflow.ellipsis),
            if (subtitle != null)
              Text(subtitle!,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: C.muted, fontWeight: FontWeight.w400)),
          ]),
        ),
      ]);
}

/// Monograma con degradado estable según el nombre.
class Monogram extends StatelessWidget {
  const Monogram(this.name, {super.key, this.size = 46});
  final String name;
  final double size;

  static const _palettes = [
    [Color(0xFFFFB224), Color(0xFFFF6B1A)],
    [Color(0xFFFF6B1A), Color(0xFFE8364F)],
    [Color(0xFFFF6FA8), Color(0xFFB18CFF)],
    [Color(0xFF5B9DFF), Color(0xFF2DD4BF)],
    [Color(0xFF34D399), Color(0xFF9BE15D)],
    [Color(0xFFB18CFF), Color(0xFF5B9DFF)],
    [Color(0xFFFFD24D), Color(0xFFFF8A3D)],
  ];

  @override
  Widget build(BuildContext context) {
    final h = name.codeUnits.fold<int>(7, (a, c) => (a * 31 + c) & 0x7fffffff);
    final pal = _palettes[h % _palettes.length];
    final words = name.trim().split(RegExp(r'[\s\-_]+')).where((w) => w.isNotEmpty).toList();
    final initials = words.isEmpty
        ? '?'
        : (words.length == 1 ? words[0].substring(0, math.min(2, words[0].length)) : '${words[0][0]}${words[1][0]}')
            .toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.3),
        gradient: LinearGradient(colors: pal, begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: [BoxShadow(color: pal[1].withValues(alpha: 0.35), blurRadius: size * 0.4, offset: Offset(0, size * 0.1))],
      ),
      child: Text(initials, style: display(size * 0.38, color: C.onEmber, weight: FontWeight.w700, spacing: 0)),
    );
  }
}

/// Etiqueta de sección en mayúsculas.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing, this.padding = const EdgeInsets.fromLTRB(20, 20, 20, 8)});
  final String text;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(children: [
          Text(text.toUpperCase(),
              style: const TextStyle(fontSize: 11.5, letterSpacing: 1.6, fontWeight: FontWeight.w700, color: C.muted)),
          const Spacer(),
          ?trailing,
        ]),
      );
}

/// Tarjeta de servicio para la cuadrícula del proyecto.
class ServiceTile extends StatelessWidget {
  const ServiceTile({super.key, required this.svc, required this.subtitle, required this.onTap});
  final Svc svc;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        splashColor: svc.color.withValues(alpha: 0.12),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: C.line),
            gradient: LinearGradient(
              colors: [svc.color.withValues(alpha: 0.10), Colors.transparent],
              begin: Alignment.topLeft,
              end: Alignment.center,
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SvcBadge(svc, size: 42),
            const Spacer(),
            Text(svc.label, style: display(16.5, weight: FontWeight.w600, spacing: -0.2)),
            const SizedBox(height: 3),
            Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: C.muted, height: 1.3)),
          ]),
        ),
      ),
    );
  }
}

/// Cifra destacada.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, required this.color, this.loading = false});
  final String label;
  final String value;
  final Color color;
  final bool loading;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          decoration: BoxDecoration(
            color: C.surface.withValues(alpha: 0.75),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: C.line),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 8)])),
              const SizedBox(width: 6),
              Flexible(child: Text(label, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: C.muted, fontWeight: FontWeight.w600))),
            ]),
            const SizedBox(height: 8),
            loading
                ? const SizedBox(height: 30, child: Align(alignment: Alignment.centerLeft,
                    child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))))
                : Text(value, style: display(26, spacing: -1)),
          ]),
        ),
      );
}

/// Botón con degradado de fuego.
class FireButton extends StatelessWidget {
  const FireButton({super.key, required this.label, required this.onPressed, this.icon, this.busy = false});
  final String label;
  final VoidCallback? onPressed;
  final Widget? icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: enabled ? 1 : 0.6,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: C.fire,
          borderRadius: BorderRadius.circular(40),
          boxShadow: [BoxShadow(color: C.ember.withValues(alpha: 0.45), blurRadius: 28, offset: const Offset(0, 10))],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(40),
            onTap: enabled ? onPressed : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 24),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (busy)
                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: C.onEmber))
                else
                  ?icon,
                const SizedBox(width: 10),
                Text(label, style: display(17, color: C.onEmber, weight: FontWeight.w700, spacing: -0.2)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tarjeta simple con borde.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 6), this.color});
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          color: color ?? C.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: C.line),
        ),
        child: child,
      );
}

/// Fila "clave: valor" para fichas de detalle.
class KV extends StatelessWidget {
  const KV(this.k, this.v, {super.key, this.mono = false, this.onTap});
  final String k;
  final String? v;
  final bool mono;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (v == null || v!.isEmpty) return const SizedBox.shrink();
    return InkWell(
      onLongPress: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 118, child: Text(k, style: const TextStyle(color: C.muted, fontSize: 13))),
          Expanded(
            child: SelectableText(v!,
                style: TextStyle(fontSize: 13.5, fontFamily: mono ? 'monospace' : null, height: 1.35)),
          ),
        ]),
      ),
    );
  }
}
