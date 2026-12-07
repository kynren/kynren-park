/// Planning by chatting: the guest says what they want in their own words, the server's assistant turns that into the
/// planner's settings, and the plan itself is still worked out on the phone from the programme.
library;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/api.dart';
import '../../core/planner/planner.dart';
import '../../core/theme.dart';
import '../../l10n/tr.dart';
import '../../ui/controls.dart';
import '../../ui/ph.dart';
import 'plan_parts.dart';

const assistantAgreedKey = 'kynren_planner_ai_ok';

/// The most the server takes in one message.
const _longest = 500;

class _Line {
  final bool guest;
  final String text;
  final DayPlan? plan;
  const _Line(this.guest, this.text, {this.plan});
}

class AssistantSheet extends StatefulWidget {
  final PlanSettings settings;
  final String date;

  /// Takes the settings the assistant chose and gives back the plan they make.
  final DayPlan Function(PlanSettings settings) apply;
  const AssistantSheet({super.key, required this.settings, required this.date, required this.apply});

  @override
  State<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends State<AssistantSheet> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<_Line> _lines = [];
  late PlanSettings _settings = widget.settings;
  bool? _agreed;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _agreed = p.getBool(assistantAgreedKey) ?? false);
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _agree() async {
    setState(() => _agreed = true);
    (await SharedPreferences.getInstance()).setBool(assistantAgreedKey, true);
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    final history = [for (final l in _lines) {'role': l.guest ? 'guest' : 'assistant', 'text': l.text}];
    setState(() {
      _lines.add(_Line(true, text));
      _busy = true;
      _input.clear();
    });
    _toEnd();
    _Line answer;
    try {
      final r = await api('/planner/assistant', method: 'POST', body: {
        'message': text.length > _longest ? text.substring(0, _longest) : text,
        'history': history.length > 8 ? history.sublist(history.length - 8) : history,
        'settings': _settings.toJson(),
        'language': appLanguage,
        'date': widget.date,
      }).timeout(const Duration(seconds: 50)) as Map<String, dynamic>;
      _settings = PlanSettings.fromJson(r['settings'] as Map<String, dynamic>);
      if (!mounted) return;
      answer = _Line(false, r['reply'] as String? ?? '', plan: widget.apply(_settings));
    } on ApiError catch (e) {
      final said = e.serverMessage;
      answer = _Line(
        false,
        // the server's limit on how often one phone may ask answers in its own technical words
        e.status == 429 && (said == null || said.startsWith('ThrottlerException'))
            ? tr('The planning assistant is busy. Try again in a minute.')
            : said == null || e.status >= 500
                ? tr('The planning assistant is not available just now.')
                : tr(said),
      );
    } catch (_) {
      answer = _Line(false, tr('You need signal to chat. The planner works without it.'));
    }
    if (!mounted) return;
    setState(() {
      _lines.add(answer);
      _busy = false;
    });
    _toEnd();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });

  Widget _bubble(_Line l) {
    final c = context.ui;
    final plan = l.plan;
    return Align(
      alignment: l.guest ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
        decoration: BoxDecoration(color: l.guest ? c.primary : c.soft, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(l.text, style: TextStyle(fontSize: 14.5, height: 1.4, color: l.guest ? Colors.white : c.text)),
          if (plan != null && plan.stops.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final s in plan.stops)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text('${hhmm(s.start)}  ${s.meal ? tr(s.dinner ? 'Dinner at {place}' : 'Lunch at {place}', args: {'place': s.name}) : s.name}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text)),
              ),
            const SizedBox(height: 10),
            KButton(tr('See my plan'), small: true, onPressed: () => Navigator.pop(context, true)),
          ],
          if (plan != null && plan.stops.isEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('Nothing could be scheduled'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.text))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ui;
    final height = MediaQuery.sizeOf(context).height * 0.8;
    final Widget body;
    if (_agreed == null) {
      body = const SizedBox(height: 120);
    } else if (_agreed == false) {
      body = SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          PlanHeading(tr('Before you start')),
          const SizedBox(height: 10),
          Text(tr('What you type here is sent to an AI service, Anthropic, to work out your plan. Your name and account are not sent to it, and we don’t keep what you type. The service may hold it for a short time under its own terms.'), style: TextStyle(fontSize: 14.5, height: 1.45, color: c.text)),
          const SizedBox(height: 10),
          Text(tr('Please don’t type names or medical details. “Someone can’t walk far” is enough.'), style: TextStyle(fontSize: 14.5, height: 1.45, color: c.sub)),
          const SizedBox(height: 18),
          KButton(tr('Agree and start'), full: true, onPressed: _agree),
          const SizedBox(height: 10),
          KButton(tr('No thanks'), full: true, variant: ButtonVariant.soft, onPressed: () => Navigator.pop(context)),
        ]),
      );
    } else {
      body = SizedBox(
        height: height,
        child: Column(children: [
          Expanded(
            child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), children: [
              _bubble(_Line(false, tr('Tell me about your visit: who is coming, when you arrive and leave, and what you most want to see.'))),
              for (final l in _lines) _bubble(l),
              if (_busy) const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.all(8), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(children: [
              Expanded(child: KTextField(controller: _input, hint: tr('Two children, arriving at 11…'), capitalization: TextCapitalization.sentences)),
              const SizedBox(width: 10),
              KButton(tr('Send'), small: true, icon: Ph.navigationArrowFill, onPressed: _busy ? null : _send),
            ]),
          ),
        ]),
      );
    }
    // stays above the keyboard
    return Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom), child: SafeArea(top: false, child: body));
  }
}
