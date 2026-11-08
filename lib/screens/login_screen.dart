import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/auth.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ui.dart';
import 'projects_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _anim =
      AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthService.instance.addAccount();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const ProjectsScreen()));
    } catch (e) {
      if (mounted && !e.toString().contains('canceled')) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Scaffold(
      body: Stack(children: [
        // Brasas animadas de fondo
        AnimatedBuilder(
          animation: _anim,
          builder: (context, _) {
            final t = _anim.value * 2 * math.pi;
            return Stack(children: [
              _glow(size.width * 0.5 + math.cos(t) * 40 - 260, size.height * 0.28 + math.sin(t) * 30 - 260, 520,
                  C.ember, 0.42),
              _glow(size.width * 0.2 + math.sin(t) * 50 - 200, size.height * 0.42 + math.cos(t) * 40 - 200, 400,
                  C.crimson, 0.22),
              _glow(size.width * 0.8 + math.cos(t + 1) * 40 - 180, size.height * 0.2 + math.sin(t + 1) * 30 - 180,
                  360, C.flame, 0.20),
            ]);
          },
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Spacer(flex: 3),
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  color: C.bg.withValues(alpha: 0.4),
                  border: Border.all(color: C.ember.withValues(alpha: 0.35)),
                  boxShadow: [BoxShadow(color: C.ember.withValues(alpha: 0.35), blurRadius: 40)],
                ),
                child: const Center(child: FireIcon(Icons.local_fire_department_rounded, size: 52)),
              ),
              const SizedBox(height: 28),
              Text('Hoguera', style: display(56, spacing: -2.5)),
              const SizedBox(height: 6),
              Text('Tus proyectos de Firebase,\nsiempre a mano.',
                  style: display(22, weight: FontWeight.w500, color: C.text.withValues(alpha: 0.75), spacing: -0.4)),
              const SizedBox(height: 26),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in Svc.values)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: C.surface.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: C.line),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(s.icon, size: 14, color: s.color),
                      const SizedBox(width: 6),
                      Text(s.label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500)),
                    ]),
                  ),
              ]),
              const Spacer(flex: 4),
              if (_error != null) ...[
                Panel(
                  margin: const EdgeInsets.only(bottom: 16),
                  color: C.danger.withValues(alpha: 0.1),
                  child: SelectableText(_error!, style: const TextStyle(color: C.danger)),
                ),
              ],
              FireButton(
                label: 'Continuar con Google',
                icon: const Icon(Icons.arrow_forward_rounded, color: C.onEmber),
                busy: _busy,
                onPressed: _signIn,
              ),
              const SizedBox(height: 16),
              const Center(
                child: Text(
                  'Gratis, sin límites. Los datos van directos\nde tu móvil a Google.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: C.muted, fontSize: 12.5, height: 1.4),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _glow(double left, double top, double d, Color c, double a) => Positioned(
        left: left,
        top: top,
        child: IgnorePointer(
          child: Container(
            width: d,
            height: d,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [c.withValues(alpha: a), c.withValues(alpha: 0)]),
            ),
          ),
        ),
      );
}
