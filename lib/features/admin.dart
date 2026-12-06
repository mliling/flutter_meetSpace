import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/copy.dart';
import '../core/repository.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../shared/widgets.dart';

String _roleLabel(BuildContext context, String name) {
  final key = 'role_$name';
  final translated = Copy.of(context).values[key];
  if (translated != null) return translated;
  return name
      .split('_')
      .where((p) => p.isNotEmpty)
      .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
      .join(' ');
}

int? _asInt(dynamic value) =>
    value is int ? value : int.tryParse('${value ?? ''}');

class _AdminGuard extends StatelessWidget {
  final Session session;
  final String title;
  final Widget child;
  const _AdminGuard({
    required this.session,
    required this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!session.hasRole('super_admin')) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: PageBody(children: [Notice(context.t('forbidden'), error: true)]),
      );
    }
    return child;
  }
}

class _Pill extends StatelessWidget {
  final String text;
  final Color color;
  const _Pill(this.text, {this.color = Civic.blue});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(7),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12),
    ),
  );
}

class AdminDepartmentsPage extends StatefulWidget {
  final Session session;
  const AdminDepartmentsPage({super.key, required this.session});

  @override
  State<AdminDepartmentsPage> createState() => _AdminDepartmentsPageState();
}

class _AdminDepartmentsPageState extends State<AdminDepartmentsPage> {
  final search = TextEditingController();
  List<Json>? items;
  Object? error;
  Object? actionError;
  bool loading = false;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final ticket = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await MeetSpaceRepository(widget.session).departments();
      if (mounted && ticket == generation) {
        setState(() {
          items = rows(result);
          actionError = null;
        });
      }
    } catch (e) {
      if (mounted && ticket == generation) setState(() => error = e);
    } finally {
      if (mounted && ticket == generation) setState(() => loading = false);
    }
  }

  Future<void> openForm([Json? department]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => DepartmentFormPage(
          session: widget.session,
          department: department,
        ),
      ),
    );
    if (saved == true && mounted) load();
  }

  Future<void> remove(Json department) async {
    final id = _asInt(department['id']);
    if (id == null) return;
    if (!await confirm(
          context,
          context.t('deleteDepartment'),
          context.t('deleteDepartmentHint'),
        ) ||
        !mounted) {
      return;
    }
    setState(() => actionError = null);
    try {
      await MeetSpaceRepository(widget.session).deleteDepartment(id);
      if (mounted) {
        feedback(context, context.t('departmentDeleted'));
        load();
      }
    } catch (e) {
      if (mounted) setState(() => actionError = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = search.text.trim().toLowerCase();
    final filtered = (items ?? []).where((d) {
      if (q.isEmpty) return true;
      final name = '${d['name'] ?? ''}'.toLowerCase();
      final code = '${d['code'] ?? ''}'.toLowerCase();
      return name.contains(q) || code.contains(q);
    }).toList();

    return _AdminGuard(
      session: widget.session,
      title: context.t('departments'),
      child: Scaffold(
        appBar: AppBar(title: Text(context.t('departments'))),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => openForm(),
          icon: const Icon(Icons.add),
          label: Text(context.t('addDepartment')),
        ),
        body: PageBody(
          onRefresh: load,
          children: [
            Heading(
              context.t('departments'),
              subtitle: context.t('departmentsIntro'),
            ),
            TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: context.t('searchDepartments'),
                prefixIcon: const Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 16),
            if (actionError != null)
              Notice(Copy.of(context).error(actionError!), error: true),
            if (error != null)
              Failure(error!, load)
            else if (items == null)
              const Loading()
            else if (filtered.isEmpty)
              Empty(context.t('noDepartments'))
            else
              ...filtered.map((d) => _departmentCard(context, d)),
            const SizedBox(height: 72),
          ],
        ),
      ),
    );
  }

  Widget _departmentCard(BuildContext context, Json d) {
    final active = d['is_active'] != false;
    final divisionsCount = d['divisions_count'] ?? 0;
    final usersCount = d['users_count'] ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => openForm(d),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _Pill('${d['code'] ?? ''}'),
                          StatusBadge(active ? 'active' : 'inactive'),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: context.t('edit'),
                      onPressed: () => openForm(d),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: context.t('delete'),
                      onPressed: () => remove(d),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${d['name'] ?? ''}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if ('${d['description'] ?? ''}'.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${d['description']}',
                    style: const TextStyle(color: Civic.muted),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  '$divisionsCount ${context.t('divisionsCount')} · $usersCount ${context.t('usersCount')}',
                  style: const TextStyle(color: Civic.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DepartmentFormPage extends StatefulWidget {
  final Session session;
  final Json? department;
  const DepartmentFormPage({
    super.key,
    required this.session,
    this.department,
  });

  @override
  State<DepartmentFormPage> createState() => _DepartmentFormPageState();
}

class _DepartmentFormPageState extends State<DepartmentFormPage> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name, code, description;
  late bool isActive;
  bool busy = false;
  Object? error;

  @override
  void initState() {
    super.initState();
    final d = widget.department;
    name = TextEditingController(text: '${d?['name'] ?? ''}');
    code = TextEditingController(text: '${d?['code'] ?? ''}');
    description = TextEditingController(text: '${d?['description'] ?? ''}');
    isActive = d?['is_active'] != false;
  }

  @override
  void dispose() {
    name.dispose();
    code.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final body = {
        'name': name.text.trim(),
        'code': code.text.trim().toUpperCase(),
        'description': description.text.trim().isEmpty
            ? null
            : description.text.trim(),
        'is_active': isActive,
      };
      final repo = MeetSpaceRepository(widget.session);
      final id = _asInt(widget.department?['id']);
      if (id == null) {
        await repo.createDepartment(body);
      } else {
        await repo.updateDepartment(id, body);
      }
      if (mounted) {
        feedback(context, context.t('departmentSaved'));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.department != null;
    final title = context.t(isEdit ? 'editDepartment' : 'addDepartment');
    return _AdminGuard(
      session: widget.session,
      title: title,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: PageBody(
          children: [
            Heading(title),
            Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: name,
                    decoration: InputDecoration(labelText: context.t('name')),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? context.t('required')
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: code,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(labelText: context.t('code')),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? context.t('required')
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: description,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: context.t('description'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: SwitchListTile(
                      title: Text(context.t('active')),
                      value: isActive,
                      onChanged: (v) => setState(() => isActive = v),
                    ),
                  ),
                ],
              ),
            ),
            if (error != null) Notice(Copy.of(context).error(error!), error: true),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: busy ? null : save,
              child: Text(context.t(busy ? 'saving' : 'save')),
            ),
          ],
        ),
      ),
    );
  }
}

class AdminDivisionsPage extends StatefulWidget {
  final Session session;
  const AdminDivisionsPage({super.key, required this.session});

  @override
  State<AdminDivisionsPage> createState() => _AdminDivisionsPageState();
}

class _AdminDivisionsPageState extends State<AdminDivisionsPage> {
  final search = TextEditingController();
  List<Json>? items;
  List<Json> departments = [];
  int? departmentFilter;
  Object? error;
  Object? actionError;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final ticket = ++generation;
    setState(() => error = null);
    try {
      final repo = MeetSpaceRepository(widget.session);
      final results = await Future.wait([
        repo.divisions(departmentId: departmentFilter),
        repo.departments(),
      ]);
      if (mounted && ticket == generation) {
        setState(() {
          items = rows(results[0]);
          departments = rows(results[1]);
          actionError = null;
        });
      }
    } catch (e) {
      if (mounted && ticket == generation) setState(() => error = e);
    }
  }

  Future<void> openForm([Json? division]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => DivisionFormPage(
          session: widget.session,
          division: division,
          departments: departments,
        ),
      ),
    );
    if (saved == true && mounted) load();
  }

  Future<void> remove(Json division) async {
    final id = _asInt(division['id']);
    if (id == null) return;
    if (!await confirm(
          context,
          context.t('deleteDivision'),
          context.t('deleteDivisionHint'),
        ) ||
        !mounted) {
      return;
    }
    setState(() => actionError = null);
    try {
      await MeetSpaceRepository(widget.session).deleteDivision(id);
      if (mounted) {
        feedback(context, context.t('divisionDeleted'));
        load();
      }
    } catch (e) {
      if (mounted) setState(() => actionError = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = search.text.trim().toLowerCase();
    final filtered = (items ?? []).where((d) {
      if (q.isEmpty) return true;
      final name = '${d['name'] ?? ''}'.toLowerCase();
      final code = '${d['code'] ?? ''}'.toLowerCase();
      final deptName = '${d['department']?['name'] ?? ''}'.toLowerCase();
      return name.contains(q) || code.contains(q) || deptName.contains(q);
    }).toList();

    return _AdminGuard(
      session: widget.session,
      title: context.t('divisions'),
      child: Scaffold(
        appBar: AppBar(title: Text(context.t('divisions'))),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => openForm(),
          icon: const Icon(Icons.add),
          label: Text(context.t('addDivision')),
        ),
        body: PageBody(
          onRefresh: load,
          children: [
            Heading(
              context.t('divisions'),
              subtitle: context.t('divisionsIntro'),
            ),
            TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: context.t('searchDivisions'),
                prefixIcon: const Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: departmentFilter,
              isExpanded: true,
              decoration: InputDecoration(labelText: context.t('department')),
              items: [
                DropdownMenuItem<int?>(
                  value: null,
                  child: Text(context.t('allDepartments')),
                ),
                ...departments.map(
                  (d) => DropdownMenuItem<int?>(
                    value: _asInt(d['id']),
                    child: Text('${d['name']}'),
                  ),
                ),
              ],
              onChanged: (v) {
                setState(() {
                  departmentFilter = v;
                  items = null;
                });
                load();
              },
            ),
            const SizedBox(height: 16),
            if (actionError != null)
              Notice(Copy.of(context).error(actionError!), error: true),
            if (error != null)
              Failure(error!, load)
            else if (items == null)
              const Loading()
            else if (filtered.isEmpty)
              Empty(context.t('noDivisions'))
            else
              ...filtered.map((d) => _divisionCard(context, d)),
            const SizedBox(height: 72),
          ],
        ),
      ),
    );
  }

  Widget _divisionCard(BuildContext context, Json d) {
    final active = d['is_active'] != false;
    final usersCount = d['users_count'] ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => openForm(d),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _Pill('${d['code'] ?? ''}'),
                          StatusBadge(active ? 'active' : 'inactive'),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: context.t('edit'),
                      onPressed: () => openForm(d),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: context.t('delete'),
                      onPressed: () => remove(d),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${d['name'] ?? ''}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (d['department'] is Map) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${d['department']['name'] ?? ''}',
                    style: const TextStyle(color: Civic.muted),
                  ),
                ],
                if ('${d['description'] ?? ''}'.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${d['description']}',
                    style: const TextStyle(color: Civic.muted),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  '$usersCount ${context.t('usersCount')}',
                  style: const TextStyle(color: Civic.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DivisionFormPage extends StatefulWidget {
  final Session session;
  final Json? division;
  final List<Json> departments;
  const DivisionFormPage({
    super.key,
    required this.session,
    this.division,
    this.departments = const [],
  });

  @override
  State<DivisionFormPage> createState() => _DivisionFormPageState();
}

class _DivisionFormPageState extends State<DivisionFormPage> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name, code, description;
  late List<Json> departments;
  int? departmentId;
  late bool isActive;
  bool loadingLookups = false;
  bool busy = false;
  Object? loadError;
  Object? error;

  @override
  void initState() {
    super.initState();
    final d = widget.division;
    name = TextEditingController(text: '${d?['name'] ?? ''}');
    code = TextEditingController(text: '${d?['code'] ?? ''}');
    description = TextEditingController(text: '${d?['description'] ?? ''}');
    departmentId = _asInt(d?['department_id'] ?? d?['department']?['id']);
    isActive = d?['is_active'] != false;
    departments = widget.departments;
    if (departments.isEmpty) {
      loadDepartments();
    } else {
      departmentId ??= _asInt(departments.first['id']);
    }
  }

  @override
  void dispose() {
    name.dispose();
    code.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> loadDepartments() async {
    setState(() {
      loadingLookups = true;
      loadError = null;
    });
    try {
      final r = await MeetSpaceRepository(widget.session).departments();
      if (mounted) {
        setState(() {
          departments = rows(r);
          if (departmentId == null && departments.isNotEmpty) {
            departmentId = _asInt(departments.first['id']);
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => loadError = e);
    } finally {
      if (mounted) setState(() => loadingLookups = false);
    }
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final body = {
        'department_id': departmentId,
        'name': name.text.trim(),
        'code': code.text.trim().toUpperCase(),
        'description': description.text.trim().isEmpty
            ? null
            : description.text.trim(),
        'is_active': isActive,
      };
      final repo = MeetSpaceRepository(widget.session);
      final id = _asInt(widget.division?['id']);
      if (id == null) {
        await repo.createDivision(body);
      } else {
        await repo.updateDivision(id, body);
      }
      if (mounted) {
        feedback(context, context.t('divisionSaved'));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.division != null;
    final title = context.t(isEdit ? 'editDivision' : 'addDivision');
    return _AdminGuard(
      session: widget.session,
      title: title,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: PageBody(
          children: [
            Heading(title),
            if (loadError != null)
              Failure(loadError!, loadDepartments)
            else if (loadingLookups)
              const Loading()
            else ...[
              Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<int>(
                      initialValue: departmentId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.t('department'),
                      ),
                      items: departments
                          .map(
                            (d) => DropdownMenuItem<int>(
                              value: _asInt(d['id']),
                              child: Text('${d['name']}'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => departmentId = v),
                      validator: (v) =>
                          v == null ? context.t('required') : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: name,
                      decoration: InputDecoration(labelText: context.t('name')),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? context.t('required')
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: code,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(labelText: context.t('code')),
                      validator: (v) {
                        final text = v?.trim() ?? '';
                        if (text.isEmpty) return context.t('required');
                        if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(text)) {
                          return context.t('codeRule');
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: description,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: context.t('description'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: SwitchListTile(
                        title: Text(context.t('active')),
                        value: isActive,
                        onChanged: (v) => setState(() => isActive = v),
                      ),
                    ),
                  ],
                ),
              ),
              if (error != null)
                Notice(Copy.of(context).error(error!), error: true),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: busy ? null : save,
                child: Text(context.t(busy ? 'saving' : 'save')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class AdminUsersPage extends StatefulWidget {
  final Session session;
  const AdminUsersPage({super.key, required this.session});

  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  final search = TextEditingController();
  List<Json>? items;
  int page = 1, lastPage = 1, generation = 0;
  bool loading = false;
  Object? error;
  Object? actionError;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    final ticket = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await MeetSpaceRepository(
        widget.session,
      ).adminUsers(keyword: search.text, page: more ? page + 1 : 1);
      final list = (r['users'] as List? ?? []).cast<Json>();
      if (mounted && ticket == generation) {
        setState(() {
          items = more ? [...?items, ...list] : list;
          page = r['meta']?['current_page'] ?? 1;
          lastPage = r['meta']?['last_page'] ?? 1;
          actionError = null;
        });
      }
    } catch (e) {
      if (mounted && ticket == generation) setState(() => error = e);
    } finally {
      if (mounted && ticket == generation) setState(() => loading = false);
    }
  }

  Future<void> openForm([Json? user]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => UserFormPage(session: widget.session, user: user),
      ),
    );
    if (saved == true && mounted) load();
  }

  Future<void> toggleStatus(Json user) async {
    final id = _asInt(user['id']);
    if (id == null) return;
    final active = ['ACTIVE', 'ENABLED'].contains('${user['status']}');
    if (!await confirm(
          context,
          context.t(active ? 'deactivate' : 'activate'),
          context.t('toggleStatusHint'),
        ) ||
        !mounted) {
      return;
    }
    setState(() => actionError = null);
    try {
      await MeetSpaceRepository(widget.session).toggleAdminUserStatus(id);
      if (mounted) {
        feedback(context, context.t('userStatusUpdated'));
        load();
      }
    } catch (e) {
      if (mounted) setState(() => actionError = e);
    }
  }

  Future<void> remove(Json user) async {
    final id = _asInt(user['id']);
    if (id == null) return;
    if (!await confirm(
          context,
          context.t('deleteUser'),
          context.t('deleteUserHint'),
        ) ||
        !mounted) {
      return;
    }
    setState(() => actionError = null);
    try {
      await MeetSpaceRepository(widget.session).deleteAdminUser(id);
      if (mounted) {
        feedback(context, context.t('userDeleted'));
        load();
      }
    } catch (e) {
      if (mounted) setState(() => actionError = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = _asInt(widget.session.user?['id']);
    return _AdminGuard(
      session: widget.session,
      title: context.t('users'),
      child: Scaffold(
        appBar: AppBar(title: Text(context.t('users'))),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => openForm(),
          icon: const Icon(Icons.person_add_outlined),
          label: Text(context.t('addUser')),
        ),
        body: PageBody(
          onRefresh: load,
          children: [
            Heading(context.t('users'), subtitle: context.t('usersIntro')),
            TextField(
              controller: search,
              onSubmitted: (_) => load(),
              decoration: InputDecoration(
                labelText: context.t('searchUsers'),
                suffixIcon: IconButton(
                  tooltip: context.t('search'),
                  onPressed: () => load(),
                  icon: const Icon(Icons.search),
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (actionError != null)
              Notice(Copy.of(context).error(actionError!), error: true),
            if (error != null)
              Failure(error!, load)
            else if (items == null)
              const Loading()
            else if (items!.isEmpty)
              Empty(context.t('noUsers'))
            else ...[
              ...items!.map(
                (u) => _userCard(context, u, _asInt(u['id']) == currentUserId),
              ),
              if (page < lastPage)
                OutlinedButton(
                  onPressed: loading ? null : () => load(more: true),
                  child: Text(context.t('loadMore')),
                ),
            ],
            const SizedBox(height: 72),
          ],
        ),
      ),
    );
  }

  Widget _userCard(BuildContext context, Json u, bool isSelf) {
    final roles = (u['roles'] as List? ?? []).map((r) => '$r').toList();
    final active = ['ACTIVE', 'ENABLED'].contains('${u['status']}');
    final orgLine = [
      u['position'],
      u['department']?['name'],
      u['division']?['name'],
    ].where((v) => v != null && '$v'.trim().isNotEmpty).join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: isSelf ? null : () => openForm(u),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (u['status'] != null)
                            StatusBadge('${u['status']}'),
                          ...roles.map(
                            (r) => _Pill(
                              _roleLabel(context, r),
                              color: r == 'super_admin'
                                  ? Civic.navy
                                  : Civic.blue,
                            ),
                          ),
                          if (isSelf) _Pill(context.t('you'), color: Civic.teal),
                        ],
                      ),
                    ),
                    if (!isSelf) ...[
                      IconButton(
                        tooltip: context.t('edit'),
                        onPressed: () => openForm(u),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        tooltip: context.t(active ? 'deactivate' : 'activate'),
                        onPressed: () => toggleStatus(u),
                        icon: Icon(
                          active
                              ? Icons.person_off_outlined
                              : Icons.person_outline,
                        ),
                      ),
                      IconButton(
                        tooltip: context.t('delete'),
                        onPressed: () => remove(u),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${u['name'] ?? ''}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${u['email'] ?? ''}',
                  style: const TextStyle(color: Civic.muted),
                ),
                if (orgLine.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(orgLine, style: const TextStyle(color: Civic.muted)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class UserFormPage extends StatefulWidget {
  final Session session;
  final Json? user;
  const UserFormPage({super.key, required this.session, this.user});

  @override
  State<UserFormPage> createState() => _UserFormPageState();
}

class _UserFormPageState extends State<UserFormPage> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name, email, password, position;
  List<Json> departments = [];
  List<Json> divisions = [];
  List<Json> roles = [];
  final Set<int> roleIds = {};
  int? departmentId;
  int? divisionId;
  late String status;
  bool obscure = true;
  bool loadingLookups = true;
  bool busy = false;
  Object? loadError;
  Object? error;
  String? roleError;

  @override
  void initState() {
    super.initState();
    final u = widget.user;
    name = TextEditingController(text: '${u?['name'] ?? ''}');
    email = TextEditingController(text: '${u?['email'] ?? ''}');
    password = TextEditingController();
    position = TextEditingController(text: '${u?['position'] ?? ''}');
    departmentId = _asInt(u?['department']?['id']);
    divisionId = _asInt(u?['division']?['id']);
    status = '${u?['status'] ?? 'ACTIVE'}';
    loadLookups();
  }

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    password.dispose();
    position.dispose();
    super.dispose();
  }

  Future<void> loadLookups() async {
    setState(() {
      loadingLookups = true;
      loadError = null;
    });
    try {
      final repo = MeetSpaceRepository(widget.session);
      final results = await Future.wait([
        repo.departments(),
        repo.divisions(),
        repo.roles(),
      ]);
      if (!mounted) return;
      final loadedDepartments = rows(results[0]);
      final loadedDivisions = rows(results[1]);
      final loadedRoles = rows(results[2]);
      final userRoleNames = (widget.user?['roles'] as List? ?? [])
          .map((e) => '$e')
          .toSet();

      setState(() {
        departments = loadedDepartments;
        divisions = loadedDivisions;
        roles = loadedRoles;
        roleIds.clear();
        for (final role in roles) {
          final id = _asInt(role['id']);
          if (id != null && userRoleNames.contains('${role['name']}')) {
            roleIds.add(id);
          }
        }
        if (departmentId == null && departments.isNotEmpty) {
          departmentId = _asInt(departments.first['id']);
        }
        _ensureValidDivision();
      });
    } catch (e) {
      if (mounted) setState(() => loadError = e);
    } finally {
      if (mounted) setState(() => loadingLookups = false);
    }
  }

  List<Json> get _departmentDivisions => divisions
      .where((d) => _asInt(d['department_id']) == departmentId)
      .toList();

  void _ensureValidDivision() {
    final matching = _departmentDivisions;
    if (matching.isEmpty) {
      divisionId = null;
      return;
    }
    final exists = matching.any((d) => _asInt(d['id']) == divisionId);
    if (!exists) divisionId = _asInt(matching.first['id']);
  }

  Future<void> save() async {
    final validForm = form.currentState!.validate();
    if (roleIds.isEmpty) {
      setState(() => roleError = context.t('selectRole'));
      return;
    }
    if (busy || !validForm) return;
    setState(() {
      busy = true;
      error = null;
      roleError = null;
    });
    try {
      final body = <String, dynamic>{
        'name': name.text.trim(),
        'email': email.text.trim(),
        'department_id': departmentId,
        'division_id': divisionId,
        'position': position.text.trim(),
        'role_ids': roleIds.toList(),
        'status': status,
        if (password.text.isNotEmpty) 'password': password.text,
      };
      final repo = MeetSpaceRepository(widget.session);
      final id = _asInt(widget.user?['id']);
      if (id == null) {
        await repo.createAdminUser(body);
      } else {
        await repo.updateAdminUser(id, body);
      }
      if (mounted) {
        feedback(context, context.t('userSaved'));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.user != null;
    final title = context.t(isEdit ? 'editUser' : 'addUser');
    final statuses = [
      'ACTIVE',
      'INACTIVE',
      'SUSPENDED',
      'LOCKED',
      if (!['ACTIVE', 'INACTIVE', 'SUSPENDED', 'LOCKED'].contains(status))
        status,
    ];
    final matchingDivisions = _departmentDivisions;

    return _AdminGuard(
      session: widget.session,
      title: title,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: PageBody(
          children: [
            Heading(title),
            if (loadError != null)
              Failure(loadError!, loadLookups)
            else if (loadingLookups)
              const Loading()
            else ...[
              Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: name,
                      decoration: InputDecoration(
                        labelText: context.t('fullName'),
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? context.t('required')
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: context.t('email'),
                      ),
                      validator: (v) => v == null || !v.contains('@')
                          ? context.t('validEmail')
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: password,
                      obscureText: obscure,
                      decoration: InputDecoration(
                        labelText: context.t('password'),
                        helperText: isEdit
                            ? context.t('leavePasswordBlank')
                            : context.t('passwordPolicy'),
                        suffixIcon: IconButton(
                          tooltip: context.t('showPassword'),
                          onPressed: () => setState(() => obscure = !obscure),
                          icon: Icon(
                            obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (v) {
                        final text = v ?? '';
                        if (!isEdit && text.isEmpty) {
                          return context.t('required');
                        }
                        if (text.isNotEmpty && text.length < 8) {
                          return context.t('passwordPolicy');
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: position,
                      decoration: InputDecoration(
                        labelText: context.t('position'),
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? context.t('required')
                          : null,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<int>(
                      initialValue: departmentId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.t('department'),
                      ),
                      items: departments
                          .map(
                            (d) => DropdownMenuItem<int>(
                              value: _asInt(d['id']),
                              child: Text('${d['name']}'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() {
                        departmentId = v;
                        _ensureValidDivision();
                      }),
                      validator: (v) =>
                          v == null ? context.t('required') : null,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<int>(
                      key: ValueKey('division-$departmentId-$divisionId'),
                      initialValue: divisionId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.t('division'),
                      ),
                      items: matchingDivisions
                          .map(
                            (d) => DropdownMenuItem<int>(
                              value: _asInt(d['id']),
                              child: Text('${d['name']}'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => divisionId = v),
                      validator: (v) =>
                          v == null ? context.t('required') : null,
                    ),
                    if (departmentId != null && matchingDivisions.isEmpty)
                      Notice(context.t('noDivisionsForDepartment')),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: status,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.t('status'),
                      ),
                      items: statuses
                          .map(
                            (s) => DropdownMenuItem<String>(
                              value: s,
                              child: Text(context.t(s.toLowerCase())),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => status = v);
                      },
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.t('roles'),
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 8),
                            ...roles.map((r) {
                              final id = _asInt(r['id']);
                              if (id == null) return const SizedBox.shrink();
                              return CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(_roleLabel(context, '${r['name']}')),
                                subtitle: '${r['description'] ?? ''}'.isNotEmpty
                                    ? Text('${r['description']}')
                                    : null,
                                value: roleIds.contains(id),
                                onChanged: (checked) => setState(() {
                                  if (checked == true) {
                                    roleIds.add(id);
                                  } else {
                                    roleIds.remove(id);
                                  }
                                  roleError = null;
                                }),
                              );
                            }),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (roleError != null) Notice(roleError!, error: true),
              if (error != null)
                Notice(Copy.of(context).error(error!), error: true),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: busy ? null : save,
                child: Text(context.t(busy ? 'saving' : 'save')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
