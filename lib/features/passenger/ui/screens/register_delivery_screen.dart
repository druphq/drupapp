import 'package:drup/features/passenger/ui/widgets/nearby_booking_dialog.dart';
import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/core/widgets/permission_explainer_sheet.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/passenger/model/delivery_api_models.dart';
import 'package:drup/features/passenger/model/delivery_stop.dart';
import 'package:drup/features/passenger/ui/bottomsheets/delivery_detail_bottomsheet.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/theme/app_colors.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/material.dart';
import 'package:drup/utils/phone_number.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:drup/router/app_routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drup/utils/extension.dart';

class RegisterDeliveryScreen extends ConsumerStatefulWidget {
  const RegisterDeliveryScreen({super.key});

  @override
  ConsumerState<RegisterDeliveryScreen> createState() =>
      _RegisterDeliveryScreenState();
}

/// What the sender typed on this form, kept for the app session so going
/// back to the price sheet and returning doesn't wipe it. Keyed by the
/// stop's side and place, so a changed route keeps what still fits. Cleared
/// once a booking goes through.
final Map<String, List<String>> _typedDetails = {};

String _placeKey(String side, double latitude, double longitude) =>
    '$side@${latitude.toStringAsFixed(5)},${longitude.toStringAsFixed(5)}';

class _RegisterDeliveryScreenState
    extends ConsumerState<RegisterDeliveryScreen> {
  /// Set when the booking went through: nothing is kept for next time.
  bool _booked = false;

  /// The single delivery's key in [_typedDetails], from its drop.
  String? _singleKey;
  final _recipientTextController = TextEditingController();
  final _phoneTextController = TextEditingController();
  final _packageDescriptionController = TextEditingController();
  final _commentController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  /// Multi stop only (spec 0007, AC-7): a contact for every stop and a
  /// package for every stop on the "many" side, keyed by the stop's place in
  /// the list.
  final Map<int, _StopFields> _stopFields = {};

  /// The side with several stops: drops, or pickups on a `many_pickups`
  /// delivery. Every stop on it needs a package (AC-7).
  static DeliveryStopKind _manySide(List<DeliveryStopDraft> all) =>
      all.where((s) => s.kind == DeliveryStopKind.pickup).length > 1
      ? DeliveryStopKind.pickup
      : DeliveryStopKind.dropoff;

  _StopFields _fieldsFor(
    int index,
    DeliveryStopDraft stop,
    List<DeliveryStopDraft> all,
  ) => _stopFields.putIfAbsent(index, () {
    final key = _placeKey(stop.kind.name, stop.latitude, stop.longitude);
    final typed = _typedDetails[key];
    if (typed != null) {
      return _StopFields(
        key: key,
        name: typed[0],
        phone: typed[1],
        package: typed[2],
      );
    }
    // The sender's own stop starts with their details, which they can
    // change: the one pickup when sending to several places, the one drop
    // when collecting from several places.
    final user = ref.read(userNotifierProvider).user;
    final isSenders = stop.kind != _manySide(all);
    return _StopFields(
      key: key,
      name: isSenders
          ? [
              user?.firstName,
              user?.lastName,
            ].whereType<String>().where((p) => p.trim().isNotEmpty).join(' ')
          : '',
      phone: isSenders ? (user?.phone ?? '') : '',
    );
  });

  @override
  void initState() {
    super.initState();
    final drop = ref.read(rideNotifierProvider).dropoffLocation;
    if (drop != null) {
      _singleKey = _placeKey('single', drop.latitude, drop.longitude);
      final typed = _typedDetails[_singleKey];
      if (typed != null) {
        _recipientTextController.text = typed[0];
        _phoneTextController.text = typed[1];
        _packageDescriptionController.text = typed[2];
        _commentController.text = typed[3];
      }
    }
  }

  /// Keep what was typed for the next visit, unless it was booked.
  void _keepTyped() {
    if (_booked) return;
    for (final f in _stopFields.values) {
      _typedDetails[f.key] = [f.name.text, f.phone.text, f.package.text];
    }
    final single = _singleKey;
    if (single != null && _stopFields.isEmpty) {
      _typedDetails[single] = [
        _recipientTextController.text,
        _phoneTextController.text,
        _packageDescriptionController.text,
        _commentController.text,
      ];
    }
  }

  @override
  void dispose() {
    _keepTyped();
    _recipientTextController.dispose();
    _phoneTextController.dispose();
    _packageDescriptionController.dispose();
    _commentController.dispose();
    for (final f in _stopFields.values) {
      f.dispose();
    }
    super.dispose();
  }

  /// Book a multi stop delivery with every stop's contact and package.
  Future<BookedDelivery?> _bookWithStops(List<DeliveryStopDraft> drafts) {
    String phoneOf(String raw) => normalizeNigerianPhone(raw) ?? raw.trim();
    final manySide = _manySide(drafts);
    final stops = [
      for (var i = 0; i < drafts.length; i++)
        drafts[i].withContact(
          name: _stopFields[i]!.name.text.trim(),
          phone: phoneOf(_stopFields[i]!.phone.text),
          packageDescription: drafts[i].kind == manySide
              ? _stopFields[i]!.package.text.trim()
              : null,
        ),
    ];
    final firstDrop = stops.firstWhere(
      (s) => s.kind == DeliveryStopKind.dropoff,
    );
    return ref
        .read(rideNotifierProvider.notifier)
        .bookDelivery(
          recipientName: firstDrop.contactName,
          recipientPhone: firstDrop.contactPhone,
          packageDescription: firstDrop.packageDescription ?? '',
          comment: _commentController.text.trim(),
          confirmNearby: (question) =>
              showNearbyBookingDialog(context, question),
          stops: stops,
        );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final rideState = ref.watch(rideNotifierProvider);

    final pickUpAddress = rideState.pickupLocation?.name ?? '';
    final dropOffAddress = rideState.dropoffLocation?.name ?? '';

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.surface,
        surfaceTintColor: context.colors.surface,
        elevation: 0,
        scrolledUnderElevation: 0.0,
        centerTitle: true,
        title: Text(
          'Fill delivery form',
          style: TextStyles.t1.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(
            left: 16,
            right: 16,
            bottom: 16,
            top: 8,
          ),
          child: CustomButton(
            text: 'Continue',
            isLoading: rideState.isLoading,
            onPressed: () async {
              if (_formKey.currentState?.validate() ?? false) {
                final drafts = rideState.stopDrafts;
                final bookedDelivery = drafts.isNotEmpty
                    ? await _bookWithStops(drafts)
                    : await ref
                          .read(rideNotifierProvider.notifier)
                          .bookDelivery(
                            recipientName: _recipientTextController.text.trim(),
                            recipientPhone:
                                normalizeNigerianPhone(
                                  _phoneTextController.text,
                                ) ??
                                _phoneTextController.text.trim(),
                            packageDescription: _packageDescriptionController
                                .text
                                .trim(),
                            comment: _commentController.text.trim(),
                            confirmNearby: (question) =>
                                showNearbyBookingDialog(context, question),
                          );

                if (!context.mounted) return;
                if (bookedDelivery == null) {
                  // Say why in plain words: a changed price, money owed,
                  // or a route that couldn't be planned (spec 0007).
                  final failed = ref.read(rideNotifierProvider);
                  final why = failed.errorMessage;
                  if (why != null && why.isNotEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(why),
                        duration: const Duration(seconds: 8),
                        // Money owed from a returned delivery: top up to book
                        // again (spec 0007, AC-8).
                        action: failed.errorCode == 'wallet_owed'
                            ? SnackBarAction(
                                label: 'Top up',
                                onPressed: () =>
                                    context.push(AppRoutes.paymentsRoute),
                              )
                            : null,
                      ),
                    );
                  }
                  return;
                }

                // Booked: nothing typed here is needed next time.
                _booked = true;
                _typedDetails.clear();
                // This screen closes now, so keep what is needed after it.
                final userRepo = ref.read(userRepositoryProvider);
                final authRepo = ref.read(authRepositoryProvider);
                final navigator = Navigator.of(context);
                navigator.pop();
                // First booking: say why notifications help (spec 0005),
                // before the details sheet, which can lead on to payment.
                await maybeAskForNotifications(
                  navigator.context,
                  userRepo,
                  title: 'Know when your driver arrives',
                  line:
                      "We'll tell you when a driver accepts, arrives, and when your trip ends.",
                  onAllowed: authRepo.registerDeviceToken,
                );
                if (!navigator.mounted) return;
                _showBookDetailBottomsheet(
                  context: navigator.context,
                  bookedDelivery: bookedDelivery,
                );
              }
            },
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: rideState.isMultiStop
              ? [
                  // ── One card per stop (spec 0007) ─────────────────────
                  for (final (i, stop) in rideState.stopDrafts.indexed) ...[
                    _buildStopCard(i, stop, rideState.stopDrafts),
                    const Gap(12),
                  ],
                  _card(
                    title: 'Comment (optional)',
                    icon: Icons.notes,
                    child: TextFormField(
                      controller: _commentController,
                      textCapitalization: TextCapitalization.sentences,
                      maxLines: null,
                      decoration: _inputDecoration('Leave a comment'),
                      style: _inputTextStyle,
                    ),
                  ),
                  const Gap(32),
                ]
              : [
                  // ── Route card ─────────────────────────────────────────────
                  _buildRouteCard(pickUpAddress, dropOffAddress),
                  const Gap(12),

                  // ── Recipient card ─────────────────────────────────────────
                  _buildRecipientCard(),
                  const Gap(12),

                  // ── Package card ───────────────────────────────────────────
                  _buildPackageCard(),
                  const Gap(32),
                ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Route card – pickup & dropoff with dot-line
  // ---------------------------------------------------------------------------

  Widget _buildRouteCard(String pickup, String dropoff) {
    return _card(
      title: 'Route',
      icon: Icons.route_outlined,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Dots + line
            Column(
              children: [
                Container(
                  height: 18,
                  width: 18,
                  decoration: const BoxDecoration(
                    color: AppColors.pickupMarker,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.circle,
                    color: context.colors.onAccent,
                    size: 8,
                  ),
                ),
                Expanded(
                  child: Container(width: 2, color: context.colors.divider),
                ),
                Icon(Icons.location_on, size: 22, color: context.colors.error),
              ],
            ),
            const Gap(12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pickup',
                    style: TextStyles.t2.copyWith(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const Gap(2),
                  Text(
                    pickup.isNotEmpty ? pickup : 'Pickup Address',
                    style: TextStyles.t2.copyWith(fontSize: 14),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const Gap(16),
                  Text(
                    'Dropoff',
                    style: TextStyles.t2.copyWith(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  const Gap(2),
                  Text(
                    dropoff.isNotEmpty ? dropoff : 'Dropoff Address',
                    style: TextStyles.t2.copyWith(fontSize: 14),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Recipient card
  // ---------------------------------------------------------------------------

  Widget _buildRecipientCard() {
    return _card(
      title: 'Recipient',
      icon: Icons.person_outline,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fieldLabel('Recipient Name'),
          const Gap(6),
          TextFormField(
            controller: _recipientTextController,
            autofocus: true,
            autocorrect: false,
            keyboardType: TextInputType.name,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Recipient name is required';
              }
              return null;
            },
            decoration: _inputDecoration('Enter recipient name'),
            style: _inputTextStyle,
          ),
          const Gap(14),
          _fieldLabel('Phone Number'),
          const Gap(6),
          TextFormField(
            controller: _phoneTextController,
            autocorrect: false,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Phone number is required';
              }
              if (normalizeNigerianPhone(value) == null) {
                return 'Enter a Nigerian phone number, like 0803 123 4567';
              }
              return null;
            },
            decoration: _inputDecoration('Enter phone number'),
            style: _inputTextStyle,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Package card
  // ---------------------------------------------------------------------------

  Widget _buildPackageCard() {
    return _card(
      title: 'Package',
      icon: Icons.inventory_2_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fieldLabel('Description'),
          const Gap(6),
          TextFormField(
            controller: _packageDescriptionController,
            autocorrect: false,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.sentences,
            maxLines: null,
            minLines: 1,
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Package description is required';
              }
              return null;
            },
            decoration: _inputDecoration('Describe your package'),
            style: _inputTextStyle,
          ),
          const Gap(14),
          _fieldLabel('Comment (optional)'),
          const Gap(6),
          TextFormField(
            controller: _commentController,
            autocorrect: false,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.sentences,
            maxLines: null,
            minLines: 1,
            decoration: _inputDecoration('Leave a comment'),
            style: _inputTextStyle,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Stop card (multi stop, spec 0007): who to meet there, and the parcel
  // ---------------------------------------------------------------------------

  Widget _buildStopCard(
    int index,
    DeliveryStopDraft stop,
    List<DeliveryStopDraft> all,
  ) {
    final fields = _fieldsFor(index, stop, all);
    final isPickup = stop.kind == DeliveryStopKind.pickup;
    final onManySide = stop.kind == _manySide(all);
    final number = all.take(index + 1).where((s) => s.kind == stop.kind).length;
    // Only the "many" side is numbered: "Pickup 2", "Drop 3".
    final title = isPickup
        ? (onManySide ? 'Pickup $number' : 'Pickup')
        : (onManySide ? 'Drop $number' : 'Drop');
    String? required(String? v, String what) =>
        (v == null || v.trim().isEmpty) ? '$what is required' : null;
    return _card(
      title: '$title · ${stop.name}',
      icon: isPickup ? Icons.store_outlined : Icons.location_on_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fieldLabel(isPickup ? 'Contact at pickup' : 'Recipient name'),
          const Gap(6),
          TextFormField(
            controller: fields.name,
            keyboardType: TextInputType.name,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
            validator: (v) => required(v, 'Name'),
            decoration: _inputDecoration('Enter name'),
            style: _inputTextStyle,
          ),
          const Gap(14),
          _fieldLabel('Phone Number'),
          const Gap(6),
          TextFormField(
            controller: fields.phone,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            validator: (v) {
              if (v == null || v.trim().isEmpty)
                return 'Phone number is required';
              if (normalizeNigerianPhone(v) == null) {
                return 'Enter a Nigerian phone number, like 0803 123 4567';
              }
              return null;
            },
            decoration: _inputDecoration('Enter phone number'),
            style: _inputTextStyle,
          ),
          if (onManySide) ...[
            const Gap(14),
            _fieldLabel('Package'),
            const Gap(6),
            TextFormField(
              controller: fields.package,
              textInputAction: TextInputAction.next,
              textCapitalization: TextCapitalization.sentences,
              validator: (v) => required(v, 'Package description'),
              decoration: _inputDecoration(
                isPickup ? 'What to collect here' : 'What goes to this drop',
              ),
              style: _inputTextStyle,
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Reusable helpers
  // ---------------------------------------------------------------------------

  Widget _card({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(Corners.c20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyles.t1.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const Gap(14),
          child,
        ],
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Text(
      text,
      style: TextStyles.t2.copyWith(
        fontSize: 13,
        color: context.colors.textSecondary,
        fontWeight: FontWeight.w500,
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c8),
        borderSide: BorderSide(color: context.colors.divider),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c20),
        borderSide: BorderSide(color: context.colors.divider),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c20),
        borderSide: BorderSide(color: context.colors.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c20),
        borderSide: BorderSide(color: context.colors.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Corners.c20),
        borderSide: BorderSide(color: context.colors.error, width: 1.5),
      ),
      filled: true,
      fillColor: context.colors.surfaceMuted,
      contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
      hintText: hint,
      hintStyle: TextStyles.t2.copyWith(
        color: context.colors.textHint,
        fontSize: 14,
      ),
    );
  }

  TextStyle get _inputTextStyle =>
      TextStyles.t2.copyWith(color: context.colors.textPrimary, fontSize: 14);

  void _showBookDetailBottomsheet({
    required BuildContext context,
    required BookedDelivery bookedDelivery,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) =>
          DeliveryDetailBottomsheet(bookedDelivery: bookedDelivery),
    );
  }
}

/// The text fields of one stop's card.
class _StopFields {
  _StopFields({
    required this.key,
    required String name,
    required String phone,
    String package = '',
  }) : name = TextEditingController(text: name),
       phone = TextEditingController(text: phone),
       package = TextEditingController(text: package);

  /// Where what was typed is kept between visits.
  final String key;
  final TextEditingController name;
  final TextEditingController phone;
  final TextEditingController package;

  void dispose() {
    name.dispose();
    phone.dispose();
    package.dispose();
  }
}
