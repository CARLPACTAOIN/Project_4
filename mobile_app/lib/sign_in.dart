// Sign-in: the one place the app shows the land itself. A photograph of the
// Nagacadan terraces fills the screen; the form sits on a paper sheet whose top
// edge steps up like the terraces of the mark, with the amber point on the
// lowest step.
import 'package:flutter/material.dart';

import 'brand.dart';
import 'ui.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({
    super.key,
    required this.username,
    required this.password,
    required this.busy,
    required this.error,
    required this.onSubmit,
  });
  final TextEditingController username;
  final TextEditingController password;
  final bool busy;
  final String error;
  final VoidCallback onSubmit;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen>
    with SingleTickerProviderStateMixin {
  late final entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  bool hidden = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      entrance.value = 1;
    } else if (!entrance.isAnimating && entrance.value == 0) {
      entrance.forward();
    }
  }

  @override
  void dispose() {
    entrance.dispose();
    super.dispose();
  }

  Animation<double> _phase(double begin, double end) => CurvedAnimation(
    parent: entrance,
    curve: Interval(begin, end, curve: Curves.easeOutCubic),
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final photo = _phase(0, 1);
    final words = _phase(.15, .7);
    final sheet = _phase(.3, 1);
    const step = 18.0;
    return Scaffold(
      backgroundColor: LinangColors.forest900,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // The land: the photo holds the upper two thirds, so the people
          // working the terraces sit in the open band above the headline
          // instead of behind the sheet.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.sizeOf(context).height * .68,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedBuilder(
                  animation: photo,
                  builder: (context, child) => Transform.scale(
                    scale: 1.08 - .08 * photo.value,
                    child: Opacity(opacity: photo.value, child: child),
                  ),
                  child: Image.asset(
                    'assets/images/terraces.jpg',
                    fit: BoxFit.cover,
                    alignment: const Alignment(-.12, 0),
                    semanticLabel: 'Farmers transplanting rice seedlings across flooded terraces',
                  ),
                ),
                // Scrim: forest behind the wordmark at the top and behind the
                // headline at the foot; the photo stays true in between.
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0, .18, .38, .62, 1],
                      colors: [
                        Color(0xB30E2A1F),
                        Color(0x1A0E2A1F),
                        Color(0x260E2A1F),
                        Color(0xD90E2A1F),
                        LinangColors.forest900,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            gutter + 4,
                            20,
                            gutter,
                            0,
                          ),
                          child: Row(
                            spacing: 12,
                            children: const [
                              LinangMark(size: 36, reverse: true),
                              LinangWordmark(height: 28, color: Colors.white),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      FadeTransition(
                        opacity: words,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0, .25),
                            end: Offset.zero,
                          ).animate(words),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              gutter + 4,
                              32,
                              gutter,
                              28,
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 480,
                                ),
                                child: SizedBox(
                                  width: double.infinity,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 12,
                                    children: [
                                      Text(
                                        'Every field,\non record.',
                                        style: text.displaySmall?.copyWith(
                                          color: Colors.white,
                                          fontSize: 42,
                                          height: 1.02,
                                          letterSpacing: -1.4,
                                        ),
                                      ),
                                      Text(
                                        'Farms, crops and field visits, recorded where they happen. Works without signal.',
                                        style: text.bodyLarge?.copyWith(
                                          color: LinangColors.forest100,
                                          fontSize: 16.5,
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
                      SlideTransition(
                        position: Tween(
                          begin: const Offset(0, .35),
                          end: Offset.zero,
                        ).animate(sheet),
                        child: FadeTransition(
                          opacity: sheet,
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 520),
                              child: _Sheet(step: step, child: _form(context)),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _form(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Sign in', style: text.headlineSmall),
          const SizedBox(height: 4),
          Text(
            'Use your Linang field account.',
            style: text.bodyMedium?.copyWith(color: LinangColors.inkMuted),
          ),
          const SizedBox(height: 22),
          TextField(
            controller: widget.username,
            enabled: !widget.busy,
            autofillHints: const [AutofillHints.username],
            textInputAction: TextInputAction.next,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Username'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: widget.password,
            enabled: !widget.busy,
            obscureText: hidden,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => widget.busy ? null : widget.onSubmit(),
            decoration: InputDecoration(
              labelText: 'Password',
              suffixIcon: IconButton(
                tooltip: hidden ? 'Show password' : 'Hide password',
                onPressed: () => setState(() => hidden = !hidden),
                icon: Icon(
                  hidden
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: LinangColors.forest700,
                ),
              ),
            ),
          ),
          if (widget.error.isNotEmpty) ...[
            const SizedBox(height: 16),
            Notice(widget.error),
          ],
          const SizedBox(height: 22),
          FilledButton(
            onPressed: widget.busy ? null : widget.onSubmit,
            child: widget.busy
                ? const Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    children: [
                      SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: LinangColors.forest,
                        ),
                      ),
                      Text('Signing in…'),
                    ],
                  )
                : const Text('Sign in'),
          ),
          const SizedBox(height: 18),
          Text(
            'Photo: Nagacadan Rice Terraces, Kiangan, Ifugao, by Shubert Ciencia, CC BY 2.0.',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(
              // As quiet as AA contrast on paper allows; the licence requires
              // the credit.
              color: const Color(0xFF68736C),
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// Paper sheet with the terrace-stepped top edge and the amber point.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.step, required this.child});
  final double step;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      ClipPath(
        clipper: TerraceEdge(step: step),
        child: ColoredBox(
          color: LinangColors.paper,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                gutter + 4,
                step * 2 + 26,
                gutter + 4,
                16,
              ),
              child: child,
            ),
          ),
        ),
      ),
      Positioned(
        left: gutter + 4,
        top: step * 2 - 14 - 8,
        child: const SizedBox.square(
          dimension: 14,
          child: ColoredBox(color: LinangColors.harvest),
        ),
      ),
    ],
  );
}
