import 'dart:async';

import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/skeleton.dart';
import 'package:talk_it_out/core/ui/depth.dart';
import 'package:talk_it_out/core/ui/appearance.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/back_disc.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/page_padding.dart';
import 'package:talk_it_out/core/ui/premium_badge.dart';
import 'package:talk_it_out/core/widgets/safe_image.dart';
import 'package:talk_it_out/features/discovery/data/discovery_models.dart';

/// Find people (Run 145, `API.md` 84): people from your branch first, then
/// filters for branch and technology (ML, NLP, deep learning, web…), each
/// result with the reason it was shown. Tap someone to see their profile
/// and every post they made.
class FindPeopleScreen extends ConsumerStatefulWidget {
  const FindPeopleScreen({super.key});

  @override
  ConsumerState<FindPeopleScreen> createState() => _FindPeopleScreenState();
}

class _FindPeopleScreenState extends ConsumerState<FindPeopleScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  String? _branch; // null = all, 'mine', or a branch id
  final _tech = <String>{};
  var _near = false;
  DiscoverResult? _result;
  String? _error;
  var _loading = true;
  var _token = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = ++_token;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(discoveryRepositoryProvider)
          .discoverPeople(
            query: _search.text,
            branch: _branch,
            tech: _tech.toList(),
            near: _near,
          );
      if (!mounted || token != _token) return;
      setState(() {
        _result = result;
        _loading = false;
      });
    } on RepositoryException catch (e) {
      if (!mounted || token != _token) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() {
        _error = AppStrings.errorGeneric;
        _loading = false;
      });
    }
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  void _setBranch(String? id) {
    setState(() => _branch = id);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    // Wide screens use the space (Run 160): up to three columns of people.
    final hPad = pageHPad(width, maxContent: width >= 1100 ? 1240 : 920);
    final result = _result;
    final branches = result?.branches ?? const <(String, String)>[];
    final tech = result?.tech ?? const <(String, String)>[];
    final myBranchLabel = result?.myBranch == null
        ? null
        : branches
              .where((b) => b.$1 == result!.myBranch)
              .map((b) => b.$2)
              .firstOrNull;
    final items = result?.items ?? const <DiscoveredPerson>[];
    return Scaffold(
      backgroundColor: Brand.soft,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const BackDisc(),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/feed'),
        ),
        title: const Text('Find people'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const ValueKey('find-people'),
          padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 40),
          children: [
            _Hero(
              search: _search,
              onSearch: _onSearch,
              quick: [
                _Pick(
                  keyId: 'branch-mine',
                  icon: PhosphorIconsRegular.graduationCap,
                  label: myBranchLabel == null
                      ? 'My branch'
                      : 'My branch · $myBranchLabel',
                  on: _branch == 'mine',
                  dark: true,
                  enabled: result?.myBranch != null,
                  onTap: () => _setBranch(_branch == 'mine' ? null : 'mine'),
                ),
                _Pick(
                  keyId: 'near-me',
                  icon: PhosphorIconsRegular.mapPin,
                  label: result?.myCity == null
                      ? 'Near me'
                      : 'Near me · ${result!.myCity}',
                  on: _near,
                  dark: true,
                  enabled: result?.myCity != null,
                  onTap: () {
                    setState(() => _near = !_near);
                    _load();
                  },
                ),
              ],
              hint: result != null && result.myCity == null && !_loading
                  ? 'Add your city and college to your profile to see '
                        'people near you and from your branch.'
                  : null,
            ),
            const SizedBox(height: 18),
            const _Heading('Branch'),
            _ChipRow(
              children: [
                _Pick(
                  keyId: 'branch-all',
                  label: 'All branches',
                  on: _branch == null,
                  onTap: () => _setBranch(null),
                ),
                for (final (id, label) in branches)
                  _Pick(
                    keyId: 'branch-$id',
                    label: label,
                    on: _branch == id,
                    onTap: () => _setBranch(id),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const _Heading('Skills and tech'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (id, label) in tech)
                  _Pick(
                    keyId: 'tech-$id',
                    icon: _techIcon(id),
                    label: label,
                    on: _tech.contains(id),
                    check: true,
                    onTap: () {
                      setState(() {
                        if (!_tech.remove(id)) _tech.add(id);
                      });
                      _load();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 20),
            if (_loading && result == null)
              const SkeletonCards(count: 4)
            else if (_error != null)
              _Message(
                text: _error!,
                action: TextButton(
                  onPressed: _load,
                  child: const Text(AppStrings.retry),
                ),
              )
            else if (result != null && items.isEmpty)
              const _Message(
                text: 'Nobody matches these filters yet. Try fewer filters.',
              )
            else if (result != null) ...[
              Row(
                children: [
                  Text(
                    '${items.length} ${items.length == 1 ? 'person' : 'people'}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Brand.ink,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '· best match first',
                    style: TextStyle(fontSize: 13, color: Brand.inkSoft),
                  ),
                  if (_loading) ...[
                    const Spacer(),
                    const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              // A "Top match" only when there is a real reason for it.
              if ((items.first.reason ?? '').isNotEmpty) ...[
                _TopMatch(person: items.first),
                const SizedBox(height: 12),
              ],
              _Grid(
                columns: width - 2 * hPad >= 1040
                    ? 3
                    : width - 2 * hPad >= 640
                    ? 2
                    : 1,
                children: [
                  for (final p in items.skip(
                    (items.first.reason ?? '').isNotEmpty ? 1 : 0,
                  ))
                    _PersonCard(person: p),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

IconData _techIcon(String id) => switch (id) {
  'ml' || 'dl' || 'nlp' || 'ai' => PhosphorIconsRegular.sparkle,
  'web' => PhosphorIconsRegular.globe,
  'mobile' => PhosphorIconsRegular.deviceMobile,
  'cloud' => PhosphorIconsRegular.cloud,
  _ => PhosphorIconsRegular.code,
};

String _initials(String name) {
  final s = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .take(2)
      .map((w) => w[0].toUpperCase())
      .join();
  return s.isEmpty ? '?' : s;
}

/// The black header: title, search and the two quick filters.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.search,
    required this.onSearch,
    required this.quick,
    this.hint,
  });

  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final List<Widget> quick;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF151413), Color(0xFF2B2824), Color(0xFF3A352D)],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Meet people who build what you build',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              height: 1.2,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your branch first, then people near you and people who share your '
            'tech. Tap anyone to see everything they have posted.',
            style: TextStyle(color: Brand.inkFaint, fontSize: 13.5),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('find-search'),
            controller: search,
            onChanged: onSearch,
            style: TextStyle(color: Colors.white),
            cursorColor: Colors.white,
            decoration: InputDecoration(
              hintText: 'Search names, skills, colleges',
              hintStyle: const TextStyle(color: Color(0xFF8B8B93)),
              prefixIcon: const Icon(
                PhosphorIconsRegular.magnifyingGlass,
                size: 19,
                color: Color(0xFFD4D4D8),
              ),
              filled: true,
              fillColor: const Color(0x1AFFFFFF),
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0x66FFFFFF)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: quick),
          if (hint != null) ...[
            const SizedBox(height: 10),
            Text(
              hint!,
              style: const TextStyle(color: Color(0xFF8B8B93), fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({required this.columns, required this.children});
  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (columns == 1) {
      return Column(
        children: [
          for (final c in children)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: c),
        ],
      );
    }
    return Column(
      children: [
        for (var i = 0; i < children.length; i += columns)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var c = 0; c < columns; c++) ...[
                    if (c > 0) const SizedBox(width: 12),
                    Expanded(
                      child: i + c < children.length
                          ? children[i + c]
                          : const SizedBox(),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8, left: 2),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: Brand.ink,
      ),
    ),
  );
}

class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 38,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: children.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) => children[i],
    ),
  );
}

class _Pick extends StatelessWidget {
  const _Pick({
    required this.keyId,
    required this.label,
    required this.on,
    required this.onTap,
    this.check = false,
    this.icon,
    this.dark = false,
    this.enabled = true,
  });

  final String keyId;
  final String label;
  final bool on;
  final bool check;
  final IconData? icon;

  /// On the black hero: white when on, translucent when off.
  final bool dark;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    final Color edge;
    if (dark) {
      // On the always-dark header: fixed white and near-black.
      bg = on ? Colors.white : const Color(0x14FFFFFF);
      fg = on ? const Color(0xFF0B0B0C) : Colors.white;
      edge = on ? Colors.white : const Color(0x33FFFFFF);
    } else {
      bg = on ? Brand.accent : Brand.card;
      fg = on ? Brand.onAccent : Brand.ink;
      edge = on ? Brand.ink : Brand.border;
    }
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: bg,
        shape: StadiumBorder(side: BorderSide(color: edge)),
        child: InkWell(
          key: ValueKey(keyId),
          customBorder: const StadiumBorder(),
          onTap: enabled ? onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 38),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (check && on)
                    Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: Icon(
                        PhosphorIconsRegular.check,
                        size: 14,
                        color: fg,
                      ),
                    )
                  else if (icon != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(icon, size: 15, color: fg),
                    ),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: fg,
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
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 30),
    child: Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: Brand.inkSoft),
        ),
        ?action,
      ],
    ),
  );
}

/// A round photo with a blue ring for verified (Premium) members.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.person, required this.size});
  final DiscoveredPerson person;
  final double size;

  @override
  Widget build(BuildContext context) {
    final image = safeImageProvider(person.avatarUrl);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(person.premium ? 2.5 : 0),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: person.premium
            ? LinearGradient(colors: Brand.ringGradient)
            : null,
      ),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Brand.ink,
          border: person.premium
              ? Border.all(color: Brand.card, width: 2)
              : null,
          image: image == null
              ? null
              : DecorationImage(
                  image: image,
                  fit: BoxFit.cover,
                  colorFilter: trueColorsFilter(context),
                ),
        ),
        alignment: Alignment.center,
        child: image == null
            ? Text(
                _initials(person.name),
                style: TextStyle(
                  color: Brand.onAccent,
                  fontWeight: FontWeight.w700,
                  fontSize: size * 0.32,
                ),
              )
            : null,
      ),
    );
  }
}

class _NameLine extends StatelessWidget {
  const _NameLine({required this.person, this.color, this.size = 15.5});
  final DiscoveredPerson person;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(
        child: Text(
          person.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w800,
            color: color ?? Brand.ink,
            letterSpacing: -0.2,
          ),
        ),
      ),
      if (person.premium) ...[
        const SizedBox(width: 4),
        PremiumBadge(size: size),
      ],
    ],
  );
}

class _TechChips extends StatelessWidget {
  const _TechChips({required this.tech, this.dark = false});
  final List<String> tech;
  final bool dark;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final t in tech)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: dark ? const Color(0x1FFFFFFF) : Brand.muted,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            t,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: dark ? Brand.onAccent : Brand.ink,
            ),
          ),
        ),
    ],
  );
}

/// Why someone is suggested, highlighted.
class _ReasonPill extends StatelessWidget {
  const _ReasonPill({required this.text, this.dark = false});
  final String text;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: dark ? const Color(0x26FFFFFF) : Brand.accentSoft,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          PhosphorIconsFill.sparkle,
          size: 13,
          color: dark ? Brand.peach : Brand.accent,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: dark ? Brand.onAccent : Brand.accentInk,
            ),
          ),
        ),
      ],
    ),
  );
}

String _placeLine(DiscoveredPerson p) => [
  p.branchLabel,
  p.school,
].whereType<String>().where((x) => x.isNotEmpty).join(' · ');

/// The best match, shown large on black.
class _TopMatch extends StatelessWidget {
  const _TopMatch({required this.person});
  final DiscoveredPerson person;

  @override
  Widget build(BuildContext context) {
    final p = person;
    final place = _placeLine(p);
    return Tilt3D(
      radius: 24,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('person-${p.id}'),
          borderRadius: BorderRadius.circular(22),
          onTap: () => context.push('/people/${p.id}'),
          child: Ink(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF151413),
                  Color(0xFF2B2824),
                  Color(0xFF3A352D),
                ],
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 22,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0x33F1ECE2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'TOP MATCH',
                    style: TextStyle(
                      color: Brand.peach,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _Avatar(person: p, size: 64),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _NameLine(person: p, color: Colors.white, size: 19),
                          if (p.handle != null)
                            Text(
                              '@${p.handle}',
                              style: TextStyle(
                                color: Brand.inkFaint,
                                fontSize: 13,
                              ),
                            ),
                          if (p.headline.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              p.headline,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Brand.border,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (place.isNotEmpty || p.location.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _MetaLine(person: p, place: place, dark: true),
                ],
                if (p.tech.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _TechChips(tech: p.tech, dark: true),
                ],
                if ((p.reason ?? '').isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _ReasonPill(text: p.reason!, dark: true),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      '${p.postCount} ${p.postCount == 1 ? 'post' : 'posts'}',
                      style: TextStyle(
                        color: Brand.inkFaint,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'View profile',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      PhosphorIconsRegular.arrowRight,
                      size: 15,
                      color: Colors.white,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({
    required this.person,
    required this.place,
    this.dark = false,
  });
  final DiscoveredPerson person;
  final String place;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final soft = dark ? Brand.inkFaint : Brand.inkSoft;
    final city = person.location.split(',').first.trim();
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (place.isNotEmpty)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(PhosphorIconsRegular.graduationCap, size: 14, color: soft),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Text(
                  place,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: soft),
                ),
              ),
            ],
          ),
        if (city.isNotEmpty)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(PhosphorIconsRegular.mapPin, size: 14, color: soft),
              const SizedBox(width: 4),
              Text(city, style: TextStyle(fontSize: 12.5, color: soft)),
              if (person.near) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'Near you',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF166534),
                    ),
                  ),
                ),
              ],
            ],
          ),
      ],
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({required this.person});
  final DiscoveredPerson person;

  @override
  Widget build(BuildContext context) {
    final p = person;
    final place = _placeLine(p);
    return Tilt3D(
      child: Material(
        color: Brand.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Brand.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('person-${p.id}'),
          onTap: () => context.push('/people/${p.id}'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _Avatar(person: p, size: 50),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _NameLine(person: p),
                              if (p.handle != null)
                                Text(
                                  '@${p.handle}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Brand.inkSoft,
                                  ),
                                ),
                              if (p.headline.isNotEmpty)
                                Text(
                                  p.headline,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13.5),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (place.isNotEmpty || p.location.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _MetaLine(person: p, place: place),
                    ],
                    if (p.tech.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _TechChips(tech: p.tech),
                    ],
                    if ((p.reason ?? '').isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _ReasonPill(text: p.reason!),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(
                      PhosphorIconsRegular.article,
                      size: 14,
                      color: Brand.inkSoft,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${p.postCount} ${p.postCount == 1 ? 'post' : 'posts'}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Brand.inkSoft,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    _ViewProfileButton(
                      key: ValueKey('view-profile-${p.id}'),
                      onTap: () => context.push('/people/${p.id}'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A real pill button, so "View profile" looks and acts like one.
class _ViewProfileButton extends StatelessWidget {
  const _ViewProfileButton({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'View profile',
    child: Material(
      color: Brand.accent,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'View profile',
                  style: TextStyle(
                    color: Brand.onAccent,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(width: 6),
                Icon(
                  PhosphorIconsRegular.arrowRight,
                  size: 15,
                  color: Brand.onAccent,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
