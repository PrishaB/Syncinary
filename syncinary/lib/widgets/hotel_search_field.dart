import 'dart:async';
import 'package:flutter/material.dart';
import '../services/city_service.dart';
import '../theme/app_theme.dart';

/// Search for hotels in a city, with Google city autocomplete as you type.
class HotelSearchField extends StatefulWidget {
  const HotelSearchField({super.key, required this.controller, this.service});
  final TextEditingController controller;
  final CityService? service;

  @override
  State<HotelSearchField> createState() => _HotelSearchFieldState();
}

class _HotelSearchFieldState extends State<HotelSearchField> {
  late final CityService _service = widget.service ?? CityService();
  Timer? _debounce;
  int _generation = 0;
  bool _loading = false;
  List<String>? _suggestions;
  String? _message;

  void _changed(String value) {
    _debounce?.cancel();
    final generation = ++_generation;
    final query = value.trim();
    setState(() {
      _suggestions = null;
      _message = null;
      _loading = query.length >= 2;
    });
    if (query.length < 2) return;
    _debounce = Timer(const Duration(milliseconds: 450), () async {
      try {
        final results = await _service.search(query);
        if (!mounted || generation != _generation) return;
        setState(() {
          _suggestions = results;
          _loading = false;
          if (results.isEmpty) {
            _message =
                'No matching cities. You can still search this destination.';
          }
        });
      } catch (_) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _loading = false;
          _message =
              'City suggestions unavailable. You can still search by city name.';
        });
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        key: const ValueKey('hotel-destination'),
        controller: widget.controller,
        onChanged: _changed,
        maxLength: 300,
        style: AppTextStyles.of(context).body,
        decoration:
            AppDecorations.inputDecoration(
              context,
              label: 'City or destination',
              prefixIcon: Icons.location_city_outlined,
            ).copyWith(
              counterText: '',
              helperText:
                  'Choose a city, then search for hotels for your stay dates.',
              helperMaxLines: 2,
            ),
      ),
      if (_loading) const LinearProgressIndicator(),
      if (_message != null)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text(_message!)),
      if (_suggestions != null) ...[
        for (final city in _suggestions!)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.location_city_outlined),
            title: Text(city),
            onTap: () {
              _debounce?.cancel();
              ++_generation;
              widget.controller.text = city;
              setState(() {
                _suggestions = null;
                _message = null;
                _loading = false;
              });
              FocusScope.of(context).unfocus();
            },
          ),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('Google Maps'),
        ),
      ],
    ],
  );
}
