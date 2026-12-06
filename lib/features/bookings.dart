import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';
import '../core/api.dart';
import '../core/attachments.dart';
import '../core/copy.dart';
import '../core/repository.dart';
import '../core/session.dart';
import '../shared/widgets.dart';
import 'booking_form.dart';

bool isImageAttachment(Json attachment) {
  final mime = '${attachment['mime_type'] ?? ''}'.toLowerCase();
  final name = '${attachment['name'] ?? ''}'.toLowerCase();
  return mime.startsWith('image/') ||
      RegExp(r'\.(png|jpe?g|gif|webp|bmp)$').hasMatch(name);
}

bool isPdfAttachment(Json attachment) {
  final mime = '${attachment['mime_type'] ?? ''}'.toLowerCase();
  final name = '${attachment['name'] ?? ''}'.toLowerCase();
  return mime == 'application/pdf' || name.endsWith('.pdf');
}

bool isPreviewableAttachment(Json attachment) =>
    isImageAttachment(attachment) || isPdfAttachment(attachment);

IconData _attachmentIcon(Json attachment) {
  if (isImageAttachment(attachment)) return Icons.image_outlined;
  if (isPdfAttachment(attachment)) return Icons.picture_as_pdf_outlined;
  return Icons.description_outlined;
}

Future<void> openBookingAttachment(
  BuildContext context,
  Session session,
  String bookingId,
  Json attachment,
) {
  if (isPreviewableAttachment(attachment)) {
    return Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AttachmentViewerPage(
          session: session,
          bookingId: bookingId,
          attachment: attachment,
        ),
      ),
    );
  }
  return openAttachment(session.api, bookingId, attachment);
}

Future<void> openBooking(BuildContext context, Session session, String id) =>
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BookingDetailPage(session: session, id: id),
      ),
    );

class BookingsPage extends StatefulWidget {
  final Session session;
  final bool approvals;
  const BookingsPage({
    super.key,
    required this.session,
    this.approvals = false,
  });
  @override
  State<BookingsPage> createState() => _BookingsPageState();
}

class _BookingsPageState extends State<BookingsPage> {
  List<Json>? items;
  Object? error;
  bool loading = false;
  int page = 1, lastPage = 1, generation = 0, seen = -1;
  String filter = 'upcoming';
  @override
  void initState() {
    super.initState();
    if (widget.approvals) widget.session.addListener(refresh);
    load();
  }

  void refresh() {
    if (mounted && !loading) load();
  }

  @override
  void dispose() {
    if (widget.approvals) widget.session.removeListener(refresh);
    super.dispose();
  }

  @override
  void didUpdateWidget(BookingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (seen != widget.session.revision) load();
  }

  Future<void> load({bool more = false}) async {
    final ticket = ++generation;
    seen = widget.session.revision;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final repo = MeetSpaceRepository(widget.session);
      final r = widget.approvals
          ? await repo.approvals()
          : await repo.bookings(page: more ? page + 1 : 1, bucket: filter);
      if (mounted && generation == ticket) {
        setState(() {
          items = more ? [...?items, ...rows(r)] : rows(r);
          page = r['meta']?['current_page'] ?? 1;
          lastPage = r['meta']?['last_page'] ?? 1;
        });
      }
    } catch (e) {
      if (mounted && generation == ticket) setState(() => error = e);
    } finally {
      if (mounted && generation == ticket) setState(() => loading = false);
    }
  }

  bool matches(Json b) {
    final status = '${b['status']}';
    if (widget.approvals) return status == 'pending';
    final terminal = ['completed', 'cancelled', 'rejected'].contains(status);
    final now = widget.session.now;
    final start = widget.session.local(b['start_at']);
    final end = widget.session.local(b['end_at']);
    final isInProgress = status == 'in_progress';
    final previous = terminal || (!isInProgress && !end.isAfter(now));
    if (filter == 'previous') return previous;
    final ongoing = !previous && (isInProgress || !start.isAfter(now));
    if (filter == 'ongoing') return ongoing;
    return !previous && !ongoing;
  }

  @override
  Widget build(BuildContext context) {
    final filtered = (items ?? []).where(matches).toList();
    final body = PageBody(
      onRefresh: load,
      children: [
        Heading(
          context.t(widget.approvals ? 'approvals' : 'myBookings'),
          subtitle: context.t(
            widget.approvals ? 'approvalsIntro' : 'myBookingsIntro',
          ),
        ),
        if (!widget.approvals) ...[
          SegmentedButton<String>(
            segments: ['upcoming', 'ongoing', 'previous']
                .map((v) => ButtonSegment(value: v, label: Text(context.t(v))))
                .toList(),
            selected: {filter},
            onSelectionChanged: (v) {
              setState(() {
                filter = v.first;
                items = null;
              });
              load();
            },
          ),
          const SizedBox(height: 16),
        ],
        if (error != null)
          Failure(error!, load)
        else if (items == null)
          const Loading()
        else ...[
          if (filtered.isEmpty)
            Empty(context.t(widget.approvals ? 'noApprovals' : 'noBookings')),
          ...filtered.map(
            (b) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dateLabel(widget.session, b['start_at']),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                if (widget.approvals && b['submitted_at'] != null)
                  Text(
                    '${context.t('submitted')}: ${dateLabel(widget.session, b['submitted_at'], 'd MMM, HH:mm')}',
                  ),
                MeetingCard(
                  session: widget.session,
                  item: b,
                  onTap: () async {
                    await openBooking(context, widget.session, '${b['id']}');
                    if (mounted) load();
                  },
                ),
                if (!widget.approvals &&
                    (b['attachments'] as List? ?? []).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: (b['attachments'] as List)
                          .cast<Json>()
                          .map(
                            (a) => ActionChip(
                              avatar: Icon(_attachmentIcon(a), size: 18),
                              label: Text('${a['name']}'),
                              onPressed: () async {
                                try {
                                  await openBookingAttachment(
                                    context,
                                    widget.session,
                                    '${b['id']}',
                                    a,
                                  );
                                } catch (e) {
                                  if (mounted) {
                                    setState(() => error = e);
                                  }
                                }
                              },
                            ),
                          )
                          .toList(),
                    ),
                  ),
              ],
            ),
          ),
          if (page < lastPage)
            OutlinedButton(
              onPressed: loading ? null : () => load(more: true),
              child: Text(context.t('loadMore')),
            ),
        ],
        if (!widget.approvals) const SizedBox(height: 72),
      ],
    );
    return widget.approvals
        ? Scaffold(
            appBar: AppBar(title: Text(context.t('approvals'))),
            body: body,
          )
        : body;
  }
}

class BookingDetailPage extends StatefulWidget {
  final Session session;
  final String id;
  const BookingDetailPage({super.key, required this.session, required this.id});
  @override
  State<BookingDetailPage> createState() => _BookingDetailPageState();
}

class _BookingDetailPageState extends State<BookingDetailPage> {
  Json? booking;
  bool busy = false;
  Object? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await MeetSpaceRepository(widget.session).booking(widget.id);
      if (mounted) {
        setState(() {
          booking = r['data'] as Json;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  Future<void> action(String action, [Json? payload]) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await MeetSpaceRepository(
        widget.session,
      ).action(widget.id, action, payload);
      if (mounted && result['data'] is Json) {
        setState(() => booking = result['data'] as Json);
      }
      widget.session.changed();
      await load();
      if (mounted) feedback(context, context.t('actionSaved'));
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> decision(String value) async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => ReasonDialog(
        title: value == 'approve'
            ? 'approve'
            : value == 'reject'
            ? 'reject'
            : 'requestRevision',
        required: value != 'approve',
      ),
    );
    if (note != null && mounted) {
      action('decision', {'decision': value, 'note': note});
    }
  }

  Future<void> cancel() async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) =>
          const ReasonDialog(title: 'cancelBooking', required: false),
    );
    if (note != null && mounted) action('cancel', {'reason': note});
  }

  Future<void> extend() async {
    final s = widget.session;
    final start = s.local(booking!['start_at']);
    final old = s.local(booking!['end_at']);
    final sameDay =
        old.year == start.year &&
        old.month == start.month &&
        old.day == start.day;
    final startDay = DateTime(start.year, start.month, start.day);
    final suggested = sameDay
        ? old.add(const Duration(minutes: 30))
        : start.add(const Duration(hours: 1));
    final initialDay = DateTime(suggested.year, suggested.month, suggested.day);
    var pickedDate = initialDay.isBefore(startDay) ? startDay : initialDay;
    var pickedTime = TimeOfDay.fromDateTime(suggested);
    final minEnd = sameDay ? old : start;
    final end = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final customEnd = s.wall(
            pickedDate,
            pickedTime.hour,
            pickedTime.minute,
          );
          final validCustom = customEnd.isAfter(minEnd);
          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                16 + MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    ctx.t('extend'),
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final date = await showDatePicker(
                              context: ctx,
                              initialDate: pickedDate,
                              firstDate: startDay,
                              lastDate: DateTime(start.year + 2),
                            );
                            if (date != null && ctx.mounted) {
                              setSheet(() => pickedDate = date);
                            }
                          },
                          icon: const Icon(Icons.event),
                          label: Text(
                            dateLabel(
                              s,
                              customEnd.toIso8601String(),
                              'd MMM yyyy',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final time = await showTimePicker(
                              context: ctx,
                              initialTime: pickedTime,
                            );
                            if (time != null && ctx.mounted) {
                              setSheet(() => pickedTime = time);
                            }
                          },
                          icon: const Icon(Icons.schedule),
                          label: Text(
                            dateLabel(s, customEnd.toIso8601String(), 'HH:mm'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!validCustom) ...[
                    const SizedBox(height: 8),
                    Text(
                      ctx.t('laterEnd'),
                      style: TextStyle(
                        color: Colors.red.shade800,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: validCustom
                        ? () => Navigator.pop(ctx, customEnd)
                        : null,
                    child: Text(
                      '${ctx.t('save')} · ${dateLabel(s, customEnd.toIso8601String(), 'd MMM, HH:mm')}',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (end == null || !mounted) return;
    await action('extend', {'end_at': end.toUtc().toIso8601String()});
  }

  Future<void> download(Json attachment) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await openBookingAttachment(context, widget.session, widget.id, attachment);
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session, b = booking;
    if (s.user == null) {
      return const Scaffold(body: SizedBox.shrink());
    }
    final owner = b?['organizer']?['id'] == s.user?['id'];
    final status = '${b?['status']}';
    return Scaffold(
      appBar: AppBar(title: Text(context.t('bookingDetails'))),
      body: PageBody(
        onRefresh: load,
        children: [
          if (b == null && error == null) const Loading(),
          if (b == null && error != null) Failure(error!, load),
          if (b != null) ...[
            if (error != null)
              Notice(Copy.of(context).error(error!), error: true),
            Heading('${b['title']}', subtitle: '${b['reference']}'),
            StatusBadge('${b['operational_status'] ?? status}'),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${b['room']?['name']}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text('${b['room']?['location']}'),
                    const Divider(),
                    Text('${dateLabel(s, b['start_at'])} · ${timeRange(s, b)}'),
                    const SizedBox(height: 8),
                    Text(
                      '${context.t('organizer')}: ${b['organizer']?['name']}',
                    ),
                    Text(
                      '${context.t('department')}: ${b['organizer']?['department'] ?? ''}',
                    ),
                    Text(
                      '${context.t('attendeeCount')}: ${b['participant_count']}',
                    ),
                    const SizedBox(height: 12),
                    Text('${b['purpose'] ?? ''}'),
                  ],
                ),
              ),
            ),
            if (['draft', 'pending', 'revision_requested'].contains(status))
              Notice(context.t('pendingHint')),
            if (b['approval_note'] != null)
              Notice('${context.t('decisionNote')}: ${b['approval_note']}'),
            if (owner &&
                s.can('booking.create') &&
                [
                  'draft',
                  'revision_requested',
                  'pending',
                ].contains(status)) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => BookingFormPage(
                              session: s,
                              room: b['room'] as Json,
                              booking: b,
                              start: s.local(b['start_at']),
                              end: s.local(b['end_at']),
                            ),
                          ),
                        );
                        if (mounted) load();
                      },
                icon: const Icon(Icons.edit_outlined),
                label: Text(
                  context.t(
                    status == 'revision_requested'
                        ? 'reviseResubmit'
                        : 'editBooking',
                  ),
                ),
              ),
            ],
            if (owner && s.can('booking.create') && status == 'draft') ...[
              const SizedBox(height: 10),
              FilledButton(
                onPressed: busy ? null : () => action('submit'),
                child: Text(context.t('submitBooking')),
              ),
            ],
            if (s.can('booking.approve') && status == 'pending') ...[
              Heading(context.t('reviewRequest')),
              Notice(context.t('approvalHint')),
              FilledButton(
                onPressed: busy ? null : () => decision('approve'),
                child: Text(context.t('approve')),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: busy ? null : () => decision('revision_requested'),
                child: Text(context.t('requestRevision')),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: busy ? null : () => decision('reject'),
                child: Text(context.t('reject')),
              ),
            ],
            if (owner &&
                status == 'approved' &&
                !s.now.isBefore(
                  s.local(b['start_at']).subtract(const Duration(minutes: 15)),
                ) &&
                s.now.isBefore(s.local(b['end_at']))) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: busy ? null : () => action('check-in'),
                child: Text(context.t('checkIn')),
              ),
            ],
            if (owner && status == 'in_progress') ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (await confirm(
                              context,
                              context.t('checkOut'),
                              context.t('checkOutHint'),
                            ) &&
                            mounted) {
                          action('check-out');
                        }
                      },
                child: Text(context.t('checkOut')),
              ),
            ],
            if (owner && ['approved', 'in_progress'].contains(status)) ...[
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: busy ? null : extend,
                child: Text(context.t('extend')),
              ),
            ],
            if (owner &&
                s.can('booking.update') &&
                [
                  'draft',
                  'pending',
                  'revision_requested',
                  'approved',
                ].contains(status))
              TextButton(
                onPressed: busy ? null : cancel,
                child: Text(context.t('cancelBooking')),
              ),
            if ((b['participants'] as List? ?? []).isNotEmpty) ...[
              Heading(context.t('staffAttendees')),
              ...(b['participants'] as List).map(
                (p) => ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text('${p['name']}'),
                ),
              ),
            ],
            if ((b['attachments'] as List? ?? []).isNotEmpty) ...[
              Heading(context.t('attachments')),
              ...(b['attachments'] as List).cast<Json>().map(
                (a) => ListTile(
                  leading: Icon(_attachmentIcon(a)),
                  title: Text('${a['name']}'),
                  trailing: Icon(
                    isPreviewableAttachment(a)
                        ? Icons.visibility_outlined
                        : Icons.open_in_new,
                  ),
                  onTap: busy ? null : () => download(a),
                ),
              ),
            ],
            Heading(context.t('history')),
            if ((b['history'] as List? ?? []).isEmpty)
              Empty(context.t('noHistory')),
            ...(b['history'] as List? ?? []).map(
              (h) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.history),
                title: Text(context.t('${h['action']}')),
                subtitle: Text(
                  '${dateLabel(s, h['created_at'], 'd MMM yyyy, HH:mm')}${h['note'] == null ? '' : '\n${h['note']}'}',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ReasonDialog extends StatefulWidget {
  final String title;
  final bool required;
  const ReasonDialog({super.key, required this.title, required this.required});
  @override
  State<ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<ReasonDialog> {
  final controller = TextEditingController();
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t(widget.title)),
    content: Form(
      key: form,
      child: TextFormField(
        controller: controller,
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        maxLength: 5000,
        decoration: InputDecoration(
          labelText: context.t(
            widget.required ? 'reasonRequired' : 'noteOptional',
          ),
        ),
        validator: (v) => widget.required && (v == null || v.trim().isEmpty)
            ? context.t('required')
            : null,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('back')),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(context, controller.text.trim());
          }
        },
        child: Text(context.t('confirm')),
      ),
    ],
  );
}

class AttachmentViewerPage extends StatefulWidget {
  final Session session;
  final String bookingId;
  final Json attachment;
  const AttachmentViewerPage({
    super.key,
    required this.session,
    required this.bookingId,
    required this.attachment,
  });
  @override
  State<AttachmentViewerPage> createState() => _AttachmentViewerPageState();
}

class _AttachmentViewerPageState extends State<AttachmentViewerPage> {
  Uint8List? bytes;
  Object? error;
  bool loading = true;
  bool openingExternal = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.session.api.download(
        '/bookings/${widget.bookingId}/attachments/${widget.attachment['id']}',
      );
      if (mounted) setState(() => bytes = data);
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> openExternal() async {
    if (openingExternal) return;
    setState(() => openingExternal = true);
    try {
      await openAttachment(
        widget.session.api,
        widget.bookingId,
        widget.attachment,
      );
    } catch (e) {
      if (mounted) feedback(context, Copy.of(context).error(e));
    } finally {
      if (mounted) setState(() => openingExternal = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = '${widget.attachment['name'] ?? ''}';
    final isImage = isImageAttachment(widget.attachment);
    return Scaffold(
      appBar: AppBar(
        title: Text(name, overflow: TextOverflow.ellipsis),
        actions: [
          if (!kIsWeb)
            IconButton(
              tooltip: context.t('openExternal'),
              onPressed: openingExternal ? null : openExternal,
              icon: const Icon(Icons.open_in_new),
            ),
        ],
      ),
      body: error != null
          ? PageBody(children: [Failure(error!, load)])
          : loading || bytes == null
          ? const Center(child: CircularProgressIndicator())
          : isImage
          ? InteractiveViewer(
              minScale: 0.5,
              maxScale: 5,
              child: Center(
                child: Image.memory(
                  bytes!,
                  fit: BoxFit.contain,
                  errorBuilder: (ctx, _, _) => PageBody(
                    children: [Notice(ctx.t('invalidResponse'), error: true)],
                  ),
                ),
              ),
            )
          : PdfViewer.data(
              bytes!,
              sourceName:
                  '${widget.bookingId}-${widget.attachment['id']}-$name',
              params: PdfViewerParams(
                errorBannerBuilder: (ctx, err, stackTrace, documentRef) =>
                    PageBody(
                      children: [Notice(ctx.t('invalidResponse'), error: true)],
                    ),
              ),
            ),
    );
  }
}
