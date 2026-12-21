import 'dart:async';
import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/features/app_config/app_config_repository.dart';
import 'package:drup/resources/app_assets.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/features/passenger/ui/widgets/location_dot_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import '../../../../di/providers.dart';
import '../../model/location_model.dart';
import 'package:drup/utils/extension.dart';

class PickDeliveryLocationScreen extends ConsumerStatefulWidget {
  const PickDeliveryLocationScreen({super.key});

  @override
  ConsumerState<PickDeliveryLocationScreen> createState() =>
      _PickDeliveryLocationScreenState();
}

class _PickDeliveryLocationScreenState
    extends ConsumerState<PickDeliveryLocationScreen> {
  final _pickupController = TextEditingController();
  final _dropoffController = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  List<LocationModel> _recentLocations = [];
  Timer? _debounceTimer;
  final focusNode1 = FocusNode();
  final focusNode2 = FocusNode();
  bool _isSearching = false;
  bool _isCurrentLocationField = false;
  bool _showCurrentLocationBtn = false;
  LocationModel? _selectedPickupLocation;
  LocationModel? _selectedDropOffLocation;

  /// Senders may add drops only when the server says so; hidden while that
  /// is loading and when it can't be read (spec 0007, AC-1).
  bool _multiStopAllowed = false;

  /// The drops after the first (spec 0007): up to 3 more, so 4 in all.
  static const _maxExtraDrops = 3;
  final List<TextEditingController> _extraControllers = [];
  final List<FocusNode> _extraFocus = [];
  final List<LocationModel?> _extraLocations = [];

  /// The extra drop being typed into, if any.
  int? _activeExtra;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _setCurrentLocationBtnVisiblity();
      _setCurrentLocation();
      _loadRecentLocations();
      _loadMultiStopSwitch();
    });
  }

  Future<void> _loadMultiStopSwitch() async {
    final allowed = await ref
        .read(appConfigRepositoryProvider)
        .multiStopDeliveries();
    if (mounted) setState(() => _multiStopAllowed = allowed);
  }

  void _addDrop() {
    if (_extraControllers.length >= _maxExtraDrops) return;
    final focus = FocusNode();
    setState(() {
      _extraControllers.add(TextEditingController());
      _extraFocus.add(focus);
      _extraLocations.add(null);
      _activeExtra = _extraControllers.length - 1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => focus.requestFocus());
  }

  void _removeDrop(int i) {
    final controller = _extraControllers.removeAt(i);
    final focus = _extraFocus.removeAt(i);
    final location = _extraLocations.removeAt(i);
    if (location != null) restoreLocationToRecent(location);
    setState(() {
      _activeExtra = null;
      _searchResults = [];
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.dispose();
      focus.dispose();
    });
  }

  /// Put a picked place into the extra drop being typed into.
  bool _fillActiveExtra(LocationModel location, String label) {
    final i = _activeExtra;
    if (i == null || i >= _extraControllers.length) return false;
    _extraControllers[i].text = label;
    setState(() => _extraLocations[i] = location);
    return true;
  }

  /// With extra drops, the sender finishes with Continue once every place
  /// is picked; the screen no longer closes by itself.
  void _continueWithStops() {
    final pickup = _selectedPickupLocation;
    final dropoff = _selectedDropOffLocation;
    final missing = pickup == null
        ? 'Pick your pickup place from the suggestions.'
        : dropoff == null || _extraLocations.any((l) => l == null)
        ? 'Pick every drop-off place from the suggestions.'
        : null;
    if (missing != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(missing)));
      return;
    }
    final rideRef = ref.read(rideNotifierProvider.notifier);
    rideRef.setIsDelivery(true);
    // Extra drops first, so the price asked for next covers every stop.
    rideRef.setExtraDrops([for (final l in _extraLocations) l!]);
    rideRef.setPickupLocation(pickup!);
    rideRef.setDropoffLocation(dropoff!);
    context.pop(true);
  }

  Future<void> _loadRecentLocations() async {
    final recentLocationsService = ref.read(recentLocationsServiceProvider);
    final locations = await recentLocationsService.getRecentLocations();
    setState(() {
      _recentLocations = locations;
    });
  }

  Future<void> _saveRecentLocation(LocationModel location) async {
    final recentLocationsService = ref.read(recentLocationsServiceProvider);
    await recentLocationsService.addRecentLocation(location);
  }

  void _setCurrentLocationBtnVisiblity() {
    final userState = ref.read(userNotifierProvider);
    final address = userState.currentLocation?.name;
    _pickupController.addListener(() {
      setState(() {
        if ((_pickupController.text.isNotEmpty &&
                _pickupController.text == address) ||
            (_dropoffController.text.isNotEmpty &&
                _dropoffController.text == address)) {
          _showCurrentLocationBtn = false;
        } else {
          _showCurrentLocationBtn = true;
        }
      });
    });

    _dropoffController.addListener(() {
      setState(() {
        if ((_pickupController.text.isNotEmpty &&
                _pickupController.text == address) ||
            (_dropoffController.text.isNotEmpty &&
                _dropoffController.text == address)) {
          _showCurrentLocationBtn = false;
        } else {
          _showCurrentLocationBtn = true;
        }
      });
    });
  }

  // If the selected location matches either pickup or dropoff, we want to hide it from recent locations list.
  void hideLocationFromRecent(LocationModel location) {
    setState(() {
      _recentLocations.removeWhere(
        (loc) =>
            loc.latitude == location.latitude &&
            loc.longitude == location.longitude,
      );
    });
  }

  // Restore a location back to the recent locations list when the field is cleared
  void restoreLocationToRecent(LocationModel location) {
    // Check if location already exists in the list to avoid duplicates
    final exists = _recentLocations.any(
      (loc) =>
          loc.latitude == location.latitude &&
          loc.longitude == location.longitude,
    );
    if (!exists) {
      setState(() {
        _recentLocations.insert(0, location);
      });
    }
  }

  void _setCurrentLocation() {
    final userState = ref.read(userNotifierProvider);
    if (userState.currentLocation != null) {
      final address = userState.currentLocation!.name;
      _pickupController.text = address ?? '';

      setState(() {
        _selectedPickupLocation = userState.currentLocation!;
      });
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _pickupController.dispose();
    _dropoffController.dispose();
    for (final c in _extraControllers) {
      c.dispose();
    }
    for (final f in _extraFocus) {
      f.dispose();
    }
    super.dispose();
  }

  void _onSearchChanged(String query) {
    // Cancel previous timer
    _debounceTimer?.cancel();

    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }

    // Show loading state immediately
    setState(() {
      _isSearching = true;
    });

    // Start new timer - only call API after 500ms of inactivity
    _debounceTimer = Timer(const Duration(milliseconds: 500), () {
      _searchAirports(query);
    });
  }

  Future<void> _searchAirports(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
      });
      return;
    }

    setState(() {
      _isSearching = true;
    });

    try {
      final mapsService = ref.read(googleMapsServiceProvider);
      final userState = ref.read(userNotifierProvider);
      final results = await mapsService.searchNigerianAddresses(
        query,
        userLocation: userState.currentLocation,
      );

      setState(() {
        _searchResults = results;
        _isSearching = false;
      });
    } catch (e) {
      setState(() {
        _isSearching = false;
        _searchResults = [];
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error searching addresses: $e')),
        );
      }
    }
  }

  void _selectLocation(Map<String, dynamic> place) {
    final location = LocationModel(
      latitude: place['latitude'],
      longitude: place['longitude'],
      name: place['name'],
      address: place['address'],
    );

    // Save to recent locations
    _saveRecentLocation(location);

    if (_fillActiveExtra(location, place['name'] ?? '')) {
      setState(() => _searchResults = []);
      return;
    }

    // Update the text field with selected address
    if (_isCurrentLocationField) {
      _pickupController.text = place['name'];
      setState(() {
        _selectedPickupLocation = location;
      });
    } else {
      _dropoffController.text = place['name'];
      setState(() {
        _selectedDropOffLocation = location;
      });
    }

    setState(() {
      _searchResults = [];
    });

    // Check if both locations are selected, then pop back to home
    _checkAndPopIfBothLocationsSelected();
  }

  void _selectRecentLocation(LocationModel location) {
    if (_fillActiveExtra(location, location.name ?? location.address ?? '')) {
      hideLocationFromRecent(location);
      return;
    }
    // Update the text field with selected address
    if (_isCurrentLocationField || focusNode1.hasFocus) {
      _pickupController.text = location.name ?? location.address ?? '';
      setState(() {
        _selectedPickupLocation = location;
      });
    } else {
      _dropoffController.text = location.name ?? location.address ?? '';
      setState(() {
        _selectedDropOffLocation = location;
      });
    }

    // Hide the selected location from recent locations list
    hideLocationFromRecent(location);

    // Check if both locations are selected, then pop back to home
    _checkAndPopIfBothLocationsSelected();
  }

  void _checkAndPopIfBothLocationsSelected() async {
    // With extra drops the sender taps Continue instead.
    if (_extraControllers.isNotEmpty) return;
    if (_pickupController.text.isNotEmpty &&
        _dropoffController.text.isNotEmpty) {
      final pickup = _selectedPickupLocation;
      final dropoff = _selectedDropOffLocation;
      if (pickup == null || dropoff == null) {
        // Only text was typed: a place has to come from the suggestions.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              pickup == null
                  ? 'Pick your pickup place from the suggestions.'
                  : 'Pick your drop-off place from the suggestions.',
            ),
          ),
        );
        return;
      }
      final rideRef = ref.read(rideNotifierProvider.notifier);

      // Set ride type to delivery
      rideRef.setIsDelivery(true);
      // A single drop: no drops left over from an earlier multi stop entry.
      rideRef.setExtraDrops(const []);

      rideRef.setPickupLocation(pickup);
      rideRef.setDropoffLocation(dropoff);

      context.pop(true);
    }
  }

  Future<void> _navigateToAirports(bool isPickup) async {
    final result = await context.push(
      '${AppRoutes.nigeriaAirportsRoute}?isPickup=$isPickup',
    );

    if (result != null && result is LocationModel) {
      // Update the text field with selected airport
      if (isPickup) {
        _pickupController.text = result.name ?? '';

        setState(() {
          _selectedPickupLocation = result;
        });
      } else {
        _dropoffController.text = result.name ?? '';
        setState(() {
          _selectedDropOffLocation = result;
        });
      }

      // Check if both locations are selected, then pop back to home
      _checkAndPopIfBothLocationsSelected();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Header with back button
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.close, color: context.colors.accent),
                    onPressed: () => context.pop(),
                  ),
                  Expanded(
                    child: Text(
                      'Delivery Route',
                      textAlign: TextAlign.center,
                      style: TextStyles.t1.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Gap(48),
                ],
              ),
            ),

            // Current Location TextField
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Corners.c20),
                  color: context.colors.surfaceMuted,
                ),
                height: Sizes.tfieldHeight,
                alignment: Alignment.center,
                child: TextField(
                  controller: _pickupController,
                  focusNode: focusNode1,
                  onTap: () => setState(() => _activeExtra = null),
                  onChanged: (value) {
                    setState(() {
                      _activeExtra = null;
                      _isCurrentLocationField = true;
                      // Typing again drops the place picked before.
                      _selectedPickupLocation = null;
                    });
                    _onSearchChanged(value);
                  },
                  autocorrect: false,
                  keyboardType: TextInputType.streetAddress,
                  textInputAction: TextInputAction.next,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(Corners.c20),
                      borderSide: BorderSide(color: context.colors.divider),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(Corners.c20),
                      borderSide: BorderSide(color: context.colors.accent, width: 2),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(Corners.c20),
                      borderSide: BorderSide(color: context.colors.accent, width: 2),
                    ),
                    prefixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Gap(16.0),
                        LocationDotWidget(
                          bgColor: context.colors.success,
                          isActive: _pickupController.text.isNotEmpty,
                        ),
                      ],
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    hintText: 'Pickup Location',
                    hintStyle: TextStyles.t2.copyWith(
                      color: context.colors.textSecondary,
                      fontSize: FontSizes.s16,
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (_pickupController.text.isNotEmpty &&
                            focusNode1.hasFocus)
                          IconButton(
                            icon: Icon(
                              Icons.cancel,
                              color: context.colors.textSecondary,
                              size: 20,
                            ),
                            onPressed: () {
                              // Restore the pickup location to recent list before clearing
                              final rideState = ref.read(rideNotifierProvider);
                              if (rideState.pickupLocation != null) {
                                restoreLocationToRecent(
                                  rideState.pickupLocation!,
                                );
                                ref
                                    .read(rideNotifierProvider.notifier)
                                    .clearPickupLocation();
                              }
                              _pickupController.clear();
                              setState(() {
                                _searchResults = [];
                              });
                            },
                          ),
                        IconButton(
                          onPressed: () => _navigateToAirports(true),
                          icon: ImageIcon(
                            AssetImage(AppAssets.flightIcon),
                            color: context.colors.accent,
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                  ),
                  style: TextStyles.t2.copyWith(
                    color: context.colors.textPrimary,
                    fontSize: FontSizes.s16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),

            const Gap(16),

            // Dropoff TextField
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Corners.c20),
                  color: context.colors.surfaceMuted,
                ),
                height: Sizes.tfieldHeight,
                alignment: Alignment.center,
                child: TextField(
                  controller: _dropoffController,
                  focusNode: focusNode2,
                  autofocus: true,
                  autocorrect: false,
                  keyboardType: TextInputType.streetAddress,
                  textInputAction: TextInputAction.done,
                  textCapitalization: TextCapitalization.sentences,
                  onTap: () => setState(() => _activeExtra = null),
                  onChanged: (value) {
                    setState(() {
                      _activeExtra = null;
                      _isCurrentLocationField = false;
                      _selectedDropOffLocation = null;
                    });
                    _onSearchChanged(value);
                  },
                  decoration: InputDecoration(
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(Corners.c20),
                      borderSide: BorderSide(color: context.colors.divider),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(Corners.c20),
                      borderSide: BorderSide(color: context.colors.accent, width: 2),
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    hintText: 'Drop off',
                    hintStyle: TextStyles.t2.copyWith(
                      color: context.colors.textSecondary,
                      fontSize: FontSizes.s16,
                    ),
                    prefixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Gap(16.0),
                        LocationDotWidget(
                          bgColor: context.colors.error,
                          isActive: _dropoffController.text.isNotEmpty,
                        ),
                      ],
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (_dropoffController.text.isNotEmpty &&
                            focusNode2.hasFocus)
                          IconButton(
                            icon: Icon(
                              Icons.cancel,
                              color: context.colors.textSecondary,
                              size: 20,
                            ),
                            onPressed: () {
                              // Restore the dropoff location to recent list before clearing
                              final rideState = ref.read(rideNotifierProvider);
                              if (rideState.dropoffLocation != null) {
                                restoreLocationToRecent(
                                  rideState.dropoffLocation!,
                                );
                                ref
                                    .read(rideNotifierProvider.notifier)
                                    .clearDropoffLocation();
                              }
                              _dropoffController.clear();
                              setState(() {
                                _searchResults = [];
                              });
                            },
                          ),
                        IconButton(
                          onPressed: () => _navigateToAirports(false),
                          icon: ImageIcon(
                            AssetImage(AppAssets.flightIcon),
                            color: context.colors.accent,
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                  ),
                  style: TextStyles.t2.copyWith(
                    color: context.colors.textPrimary,
                    fontSize: FontSizes.s16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),

            // More drops (spec 0007): each removable, then Add drop.
            for (var i = 0; i < _extraControllers.length; i++) ...[
              const Gap(16),
              _extraDropField(i),
            ],
            if (_multiStopAllowed && _extraControllers.length < _maxExtraDrops)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _addDrop,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: context.colors.accent,
                      textStyle: TextStyles.t2.copyWith(
                        fontSize: FontSizes.s16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('Add drop'),
                  ),
                ),
              ),
            // Shown with extra drops, and after the last one is removed
            // (the screen no longer closes by itself then).
            if (_extraControllers.isNotEmpty ||
                (_multiStopAllowed &&
                    _selectedPickupLocation != null &&
                    _selectedDropOffLocation != null))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: CustomButton(
                  text: 'Continue',
                  onPressed: _continueWithStops,
                ),
              ),

            // Search results section
            Expanded(
              child: SingleChildScrollView(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: [
                      _isSearching
                          ? Padding(
                              padding: EdgeInsets.symmetric(vertical: 30.0),
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    color: context.colors.textSecondary,
                                  ),
                                ),
                              ),
                            )
                          : SingleChildScrollView(
                              padding: EdgeInsets.only(top: 16.0),
                              child: Column(
                                children: [
                                  ...ListTile.divideTiles(
                                    color: context.colors.divider,
                                    tiles: [
                                      ...List.generate(_searchResults.length, (
                                        index,
                                      ) {
                                        final place = _searchResults[index];
                                        return ListTile(
                                          leading: ImageIcon(
                                            place['type']?.toLowerCase() ==
                                                    'airport'
                                                ? const AssetImage(
                                                    AppAssets.flightIcon,
                                                  )
                                                : const AssetImage(
                                                    AppAssets.locationIcon,
                                                  ),
                                            color: context.colors.textSecondary,
                                            size: 18,
                                          ),
                                          title: Text(
                                            place['name'] ?? '',
                                            style: TextStyles.t2.copyWith(
                                              fontSize: FontSizes.s15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          subtitle: Text(
                                            place['address'] ?? '',
                                            style: TextStyles.t2.copyWith(
                                              fontSize: FontSizes.s13,
                                            ),
                                          ),
                                          onTap: () => _selectLocation(place),
                                        );
                                      }),

                                      // Show Cached Recent locations if there are any
                                      if (_searchResults.isEmpty &&
                                          _recentLocations.isNotEmpty)
                                        ..._recentLocations.map(
                                          (location) => ListTile(
                                            leading: ImageIcon(
                                              const AssetImage(
                                                AppAssets.locationIcon,
                                              ),
                                              color:
                                                  context.colors.textSecondary,
                                              size: 18,
                                            ),
                                            title: Text(
                                              location.name ?? 'Unknown',
                                              style: TextStyles.t2.copyWith(
                                                fontSize: FontSizes.s15,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            subtitle: Text(
                                              location.address ?? '',
                                              style: TextStyles.t2.copyWith(
                                                fontSize: FontSizes.s13,
                                              ),
                                            ),
                                            onTap: () =>
                                                _selectRecentLocation(location),
                                          ),
                                        ),

                                      // show current location button
                                      if (_showCurrentLocationBtn)
                                        Material(
                                          clipBehavior: Clip.hardEdge,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              Corners.c8,
                                            ),
                                          ),
                                          color: Colors.transparent,
                                          child: InkWell(
                                            onTap: () {
                                              final userState = ref.read(
                                                userNotifierProvider,
                                              );
                                              if (userState.currentLocation !=
                                                  null) {
                                                final address =
                                                    userState
                                                        .currentLocation!
                                                        .name ??
                                                    'Current Location';

                                                if (focusNode1.hasFocus) {
                                                  _pickupController.text =
                                                      address;

                                                  setState(() {
                                                    _selectedPickupLocation =
                                                        userState
                                                            .currentLocation!;
                                                  });
                                                } else if (focusNode2
                                                    .hasFocus) {
                                                  _dropoffController.text =
                                                      address;

                                                  setState(() {
                                                    _selectedDropOffLocation =
                                                        userState
                                                            .currentLocation!;
                                                  });
                                                }
                                                // Check if both locations are selected
                                                _checkAndPopIfBothLocationsSelected();
                                              }
                                            },
                                            child: Padding(
                                              padding: const EdgeInsets.all(
                                                16.0,
                                              ),
                                              child: Row(
                                                children: [
                                                  Container(
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      color: context
                                                          .colors
                                                          .accent
                                                          .withValues(
                                                            alpha: 0.1,
                                                          ),
                                                    ),
                                                    padding: EdgeInsets.all(4),
                                                    child: Icon(
                                                      Icons.my_location,
                                                      size: 24,
                                                      color:
                                                          context.colors.accent,
                                                    ),
                                                  ),
                                                  Gap(10.0),
                                                  Text(
                                                    'Current location',
                                                    style: TextStyles.t1
                                                        .copyWith(
                                                          fontSize: 16.0,
                                                          fontWeight:
                                                              FontWeight.w500,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// An extra drop's field: the same look as the first drop, with a remove
  /// button (48px) so a drop added by mistake can go.
  Widget _extraDropField(int i) {
    final controller = _extraControllers[i];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Corners.c20),
          color: context.colors.surfaceMuted,
        ),
        height: Sizes.tfieldHeight,
        alignment: Alignment.center,
        child: TextField(
          controller: controller,
          focusNode: _extraFocus[i],
          autocorrect: false,
          keyboardType: TextInputType.streetAddress,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.sentences,
          onTap: () => setState(() => _activeExtra = i),
          onChanged: (value) {
            setState(() {
              _activeExtra = i;
              _extraLocations[i] = null;
            });
            _onSearchChanged(value);
          },
          decoration: InputDecoration(
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Corners.c20),
              borderSide: BorderSide(color: context.colors.divider),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Corners.c20),
              borderSide: BorderSide(color: context.colors.accent, width: 2),
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            hintText: 'Drop off ${i + 2}',
            hintStyle: TextStyles.t2.copyWith(
              color: context.colors.textSecondary,
              fontSize: FontSizes.s16,
            ),
            prefixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Gap(16.0),
                LocationDotWidget(
                  bgColor: context.colors.error,
                  isActive: controller.text.isNotEmpty,
                ),
              ],
            ),
            suffixIcon: IconButton(
              tooltip: 'Remove drop off ${i + 2}',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(Icons.close, color: context.colors.textSecondary),
              onPressed: () => _removeDrop(i),
            ),
          ),
          style: TextStyles.t2.copyWith(
            color: context.colors.textPrimary,
            fontSize: FontSizes.s16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
