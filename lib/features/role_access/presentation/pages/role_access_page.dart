import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/errors/error_handler.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../../core/widgets/app_top_header.dart';
import '../../data/datasources/role_access_remote_datasource.dart';
import '../../data/models/access_user_model.dart';

const _kBlue = Color(0xFF1A73E8);
const _kInk = Color(0xFF0F172A);
const _kMuted = Color(0xFF64748B);
const _kBorder = Color(0xFFE2E8F0);
const _kOrange = Color(0xFFEA580C);
const _kOrangeSoft = Color(0xFFFFF7ED);
const _kOrangeBorder = Color(0xFFFDBA74);

/// Role & Access — grant Transition / Training module access per L&D user.
class RoleAccessPage extends StatefulWidget {
  final bool showBackButton;

  /// When false (dormant IndexedStack child), defer GET until opened.
  final bool isActive;

  const RoleAccessPage({
    super.key,
    this.showBackButton = false,
    this.isActive = true,
  });

  @override
  State<RoleAccessPage> createState() => _RoleAccessPageState();
}

class _RoleAccessPageState extends State<RoleAccessPage> {
  final _dataSource = RoleAccessRemoteDataSourceImpl();
  final _searchCtrl = TextEditingController();

  List<AccessUserModel> _users = [];
  bool _loading = false;
  bool _hasLoaded = false;
  String? _error;
  String? _togglingKey; // "$userId:transition" | "$userId:training"

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() {}));
    if (widget.isActive) {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant RoleAccessPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive && !_hasLoaded) {
      _load();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    _hasLoaded = true;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final items = await _dataSource.getAccessUsers();
      if (!mounted) return;
      setState(() {
        _users = items;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      final parsed = AppErrorHandler.parse(e);
      setState(() {
        _loading = false;
        _error = parsed.message;
      });
      if (silent) {
        AppSnackBar.showError(context, error: e, title: parsed.title);
      }
    }
  }

  Future<void> _toggle({
    required AccessUserModel user,
    required bool isTransition,
  }) async {
    if (!user.canGrant || _togglingKey != null) return;

    final next = isTransition ? !user.transitionEnabled : !user.trainingEnabled;
    final key = '${user.id}:${isTransition ? 'transition' : 'training'}';

    setState(() => _togglingKey = key);

    // Optimistic UI
    setState(() {
      _users = _users
          .map(
            (u) => u.id != user.id
                ? u
                : u.copyWith(
                    transitionEnabled:
                        isTransition ? next : u.transitionEnabled,
                    trainingEnabled: !isTransition ? next : u.trainingEnabled,
                    enabled: (isTransition ? next : u.transitionEnabled) ||
                        (!isTransition ? next : u.trainingEnabled),
                  ),
          )
          .toList();
    });

    try {
      await _dataSource.updateAccessUser(
        userId: user.id,
        transition: isTransition ? next : null,
        training: !isTransition ? next : null,
      );
      // Re-fetch so UI matches server (enabled / both flags).
      await _load(silent: true);
      if (!mounted) return;
      AppSnackBar.success(
        context,
        message: isTransition
            ? (next ? 'Transition access enabled' : 'Transition access removed')
            : (next ? 'Training access enabled' : 'Training access removed'),
      );
    } catch (e) {
      // Revert + refresh
      await _load(silent: true);
      if (!mounted) return;
      final parsed = AppErrorHandler.parse(e);
      AppSnackBar.showError(context, error: e, title: parsed.title);
    } finally {
      if (mounted) setState(() => _togglingKey = null);
    }
  }

  List<MapEntry<String, List<AccessUserModel>>> _grouped(List<AccessUserModel> source) {
    final q = _searchCtrl.text.trim().toLowerCase();
    var filtered = source;
    if (q.isNotEmpty) {
      filtered = source.where((u) {
        return u.name.toLowerCase().contains(q) ||
            u.email.toLowerCase().contains(q) ||
            u.roleLabel.toLowerCase().contains(q) ||
            u.zoneLabel.toLowerCase().contains(q);
      }).toList();
    }

    final map = <String, List<AccessUserModel>>{};
    for (final u in filtered) {
      final key = u.zoneLabel.isEmpty ? 'Unassigned' : u.zoneLabel;
      map.putIfAbsent(key, () => []).add(u);
    }

    final entries = map.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
    for (final e in entries) {
      e.value.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final showBack = widget.showBackButton || canPop;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!showBack) const AppTopHeader(),
            _buildTitleBar(showBack: showBack),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                controller: _searchCtrl,
                style: GoogleFonts.outfit(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: _kInk,
                ),
                decoration: InputDecoration(
                  hintText: 'Search by name, email, role or zone',
                  hintStyle: GoogleFonts.outfit(
                    fontSize: 13.5,
                    color: const Color(0xFF94A3B8),
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: Color(0xFF94A3B8),
                  ),
                  suffixIcon: _searchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                          },
                        ),
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _kBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _kBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF93C5FD)),
                  ),
                ),
              ),
            ),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildTitleBar({required bool showBack}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(showBack ? 8 : 16, 8, 8, 8),
      child: Row(
        children: [
          if (showBack)
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
              color: _kInk,
            ),
          Expanded(
            child: Column(
              crossAxisAlignment:
                  showBack ? CrossAxisAlignment.center : CrossAxisAlignment.start,
              children: [
                Text(
                  'Role & Access',
                  style: GoogleFonts.outfit(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: _kInk,
                  ),
                ),
                Text(
                  'Grant Transition & Training access',
                  style: GoogleFonts.outfit(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: _kMuted,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _loading ? null : () => _load(),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded, size: 22, color: _kMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (!_hasLoaded || (_loading && _users.isEmpty)) {
      return const Center(
        child: CircularProgressIndicator(color: _kBlue),
      );
    }

    if (_error != null && _users.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded,
                  size: 40, color: Colors.redAccent),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(fontSize: 14, color: _kMuted),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kBlue,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final groups = _grouped(_users);
    if (groups.isEmpty) {
      return Center(
        child: Text(
          'No users found',
          style: GoogleFonts.outfit(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: _kMuted,
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: _kBlue,
      onRefresh: () => _load(),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: groups.length,
        itemBuilder: (context, index) {
          final entry = groups[index];
          return _ZoneGroup(
            zoneLabel: entry.key,
            users: entry.value,
            togglingKey: _togglingKey,
            onToggleTransition: (u) => _toggle(user: u, isTransition: true),
            onToggleTraining: (u) => _toggle(user: u, isTransition: false),
          );
        },
      ),
    );
  }
}

class _ZoneGroup extends StatelessWidget {
  final String zoneLabel;
  final List<AccessUserModel> users;
  final String? togglingKey;
  final ValueChanged<AccessUserModel> onToggleTransition;
  final ValueChanged<AccessUserModel> onToggleTraining;

  const _ZoneGroup({
    required this.zoneLabel,
    required this.users,
    required this.togglingKey,
    required this.onToggleTransition,
    required this.onToggleTraining,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 8),
            child: Text(
              '$zoneLabel (${users.length})',
              style: GoogleFonts.outfit(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: _kMuted,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _kBorder),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.03),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              children: [
                for (var i = 0; i < users.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  _UserRow(
                    user: users[i],
                    togglingKey: togglingKey,
                    onToggleTransition: () => onToggleTransition(users[i]),
                    onToggleTraining: () => onToggleTraining(users[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UserRow extends StatelessWidget {
  final AccessUserModel user;
  final String? togglingKey;
  final VoidCallback onToggleTransition;
  final VoidCallback onToggleTraining;

  const _UserRow({
    required this.user,
    required this.togglingKey,
    required this.onToggleTransition,
    required this.onToggleTraining,
  });

  @override
  Widget build(BuildContext context) {
    final busyTransition = togglingKey == '${user.id}:transition';
    final busyTraining = togglingKey == '${user.id}:training';

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: const Color(0xFFEFF6FF),
                child: Text(
                  user.initials,
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: _kBlue,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.name,
                      style: GoogleFonts.outfit(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: _kInk,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      user.email,
                      style: GoogleFonts.outfit(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: _kMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      user.roleLabel,
                      style: GoogleFonts.outfit(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _AccessChip(
                label: user.transitionEnabled ? 'Transition on' : 'Transition',
                active: user.transitionEnabled,
                enabled: user.canGrant,
                loading: busyTransition,
                onTap: onToggleTransition,
              ),
              _AccessChip(
                label: user.trainingEnabled ? 'Training on' : 'Training',
                active: user.trainingEnabled,
                enabled: user.canGrant,
                loading: busyTraining,
                onTap: onToggleTraining,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AccessChip extends StatelessWidget {
  final String label;
  final bool active;
  final bool enabled;
  final bool loading;
  final VoidCallback onTap;

  const _AccessChip({
    required this.label,
    required this.active,
    required this.enabled,
    required this.loading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = !enabled
        ? const Color(0xFF94A3B8)
        : active
            ? _kOrange
            : _kMuted;
    final bg = !enabled
        ? const Color(0xFFF8FAFC)
        : active
            ? _kOrangeSoft
            : Colors.white;
    final border = !enabled
        ? _kBorder
        : active
            ? _kOrangeBorder
            : _kBorder;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: (!enabled || loading) ? null : onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: fg,
                  ),
                )
              else
                Icon(
                  active ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 15,
                  color: fg,
                ),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
