import 'dart:async';
import 'dart:math';

import '../services/usage_history_api.dart';
import 'usage_history_screen.dart';
import '../widgets/samudera_theme.dart';
import '../widgets/reference_list_builder.dart';
import '../services/api_result.dart';
import '../services/session_service.dart';
import '../widgets/session_boundary.dart';
import '../widgets/visitor_access.dart';
import 'package:flutter/material.dart';
import '../models/business_calculation.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';

class AnalysisScreen extends StatelessWidget {
  final ApiService? api;
  final String? autoFishName;
  final String? autoPrice;
  final String? autoFcr;
  final String? autoPeriod;

  const AnalysisScreen({
    super.key,
    this.api,
    this.autoFishName,
    this.autoPrice,
    this.autoFcr,
    this.autoPeriod,
  });

  @override
  Widget build(BuildContext context) => SessionBoundary(
    api: api,
    private: false,
    builder: (_) => _AnalysisScreenContent(
      api: api,
      autoFishName: autoFishName,
      autoPrice: autoPrice,
      autoFcr: autoFcr,
      autoPeriod: autoPeriod,
    ),
  );
}

class _AnalysisScreenContent extends StatefulWidget {
  final String? autoFishName;
  final String? autoPrice;
  final String? autoFcr;
  final String? autoPeriod;

  final ApiService? api;
  const _AnalysisScreenContent({
    this.api,
    this.autoFishName,
    this.autoPrice,
    this.autoFcr,
    this.autoPeriod,
  });

  @override
  State<_AnalysisScreenContent> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<_AnalysisScreenContent>
    with SessionOwnedState<_AnalysisScreenContent> {
  late final ApiService _apiService = widget.api ?? ApiService();
  @override
  get stateSession => _apiService.session;
  bool get _visitor => !stateSession.hasSession;
  void _askLogin() => VisitorAccess.require(context, _apiService);

  Widget _protectInput(Widget field) => !_visitor
      ? field
      : Semantics(
          button: true,
          onTap: _askLogin,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _askLogin,
            child: ExcludeFocus(child: IgnorePointer(child: field)),
          ),
        );
  Future<ApiResult<List<dynamic>>> _loadReference(
    Future<ApiResult<List<dynamic>>> Function({
      required SessionSnapshot expectedSession,
    })
    fetch,
  ) async {
    try {
      final owner = await _apiService.session.snapshot();
      if (!sessionActive || owner.revision != _apiService.session.revision) {
        return ApiResult.failure(
          ApiFailure(kind: ApiErrorKind.staleSession, message: 'Sesi berubah.'),
        );
      }
      return fetch(expectedSession: owner);
    } catch (_) {
      return ApiResult.failure(
        ApiFailure(
          kind: ApiErrorKind.session,
          message: 'Data tidak dapat dimuat. Silakan coba kembali.',
        ),
      );
    }
  }

  late Future<ApiResult<List<dynamic>>> _fishList;

  Map<String, dynamic>? _selectedFish;
  final TextEditingController _luasKolamController = TextEditingController();
  final TextEditingController _jumlahBibitController = TextEditingController();
  final TextEditingController _hargaBibitController = TextEditingController(
    text: "200",
  );
  final TextEditingController _biayaLainController = TextEditingController(
    text: "0",
  );

  double _estimasiPanenKg = 0;
  double _kebutuhanPakanKg = 0;
  double _biayaPakan = 0;
  double _biayaBibit = 0;
  double _biayaLain = 0;
  double _totalModal = 0;
  double _omzet = 0;
  double _keuntungan = 0;

  String _statusKepadatan = "";
  Color _warnaStatusKepadatan = Colors.grey;
  bool _showResult = false;
  Map<String, Object?>? _pendingHistory;
  bool _savingHistory = false;
  bool _historyFailed = false;
  DateTime? _retryHistoryAt;
  Timer? _historyCooldown;
  DateTime? _lastCalculation;
  List<Object>? _lastValues;

  Future<void> _saveHistory() async {
    final payload = _pendingHistory;
    if (!sessionActive ||
        payload == null ||
        _savingHistory ||
        _retryHistoryAt != null) {
      return;
    }
    setState(() {
      _savingHistory = true;
      _historyFailed = false;
    });
    try {
      final owner = await stateSession.snapshot();
      if (!sessionActive || !stateSession.owns(owner)) return;
      final result = await _apiService.saveBusinessHistory(owner, payload);
      if (!sessionActive || !stateSession.owns(owner)) return;
      setState(() {
        if (result.isSuccess) {
          _pendingHistory = null;
        } else {
          _historyFailed = true;
          if (result.failure?.kind == ApiErrorKind.rateLimited) {
            final wait =
                result.failure?.retryAfter ?? const Duration(seconds: 15);
            _retryHistoryAt = DateTime.now().add(wait);
            _historyCooldown = Timer(
              wait,
              () => setState(() => _retryHistoryAt = null),
            );
          }
        }
      });
    } catch (_) {
      if (sessionActive) setState(() => _historyFailed = true);
    } finally {
      if (sessionActive) setState(() => _savingHistory = false);
    }
  }

  void _refreshFishList() {
    setState(() {
      _fishList = _loadReference(_apiService.fetchFishTypes);
    });
  }

  @override
  void initState() {
    super.initState();
    _refreshFishList();

    _fishList.then((result) {
      if (!result.isSuccess) return;
      final dataSemuaIkan = result.data!;
      if (!mounted || !sessionActive) return;
      if (widget.autoFishName != null) {
        var ikanKetemu = dataSemuaIkan.firstWhere(
          (ikan) => ikan['name'] == widget.autoFishName,
          orElse: () => null,
        );

        if (ikanKetemu != null) {
          setState(() {
            _selectedFish = ikanKetemu;
          });
        }
      }
    });

    if (widget.autoFishName != null) {
      _hargaBibitController.text = _defaultSeedPrice(widget.autoFishName!);
    }
  }

  String _defaultSeedPrice(String fishName) {
    final name = fishName.toLowerCase();
    // Preserve the first-match priority for names containing multiple terms.
    const prices = {
      'lele': '200',
      'nila': '500',
      'mas': '1000',
      'gurame': '2500',
      'patin': '800',
      'mujair': '400',
      'bawal': '300',
      'sidat': '10000',
    };
    for (final entry in prices.entries) {
      if (name.contains(entry.key)) return entry.value;
    }
    return '500';
  }

  String formatRupiah(double number) {
    final formatter = NumberFormat.currency(
      locale: 'id_ID',
      symbol: 'Rp ',
      decimalDigits: 0,
    );
    return formatter.format(number);
  }

  @override
  void dispose() {
    _historyCooldown?.cancel();
    _pendingHistory = null;
    _lastValues = null;
    _selectedFish = null;
    _luasKolamController.dispose();
    _jumlahBibitController.dispose();
    _hargaBibitController.dispose();
    _biayaLainController.dispose();
    super.dispose();
  }

  double _readInput(
    String text,
    String label, {
    bool integer = false,
    bool positive = false,
  }) {
    final value = text.trim();
    if (value.isEmpty) throw FormatException('$label wajib diisi.');
    final pattern = integer ? r'^[0-9]+$' : r'^[0-9]+(?:,[0-9]+)?$';
    if (!RegExp(pattern).hasMatch(value)) {
      throw FormatException(
        integer
            ? '$label harus bilangan bulat tanpa pemisah ribuan atau tanda negatif.'
            : '$label: gunakan angka tanpa pemisah ribuan, koma untuk desimal, tanpa tanda negatif.',
      );
    }
    final number = double.tryParse(value.replaceAll(',', '.'));
    if (number == null || !number.isFinite) {
      throw FormatException('$label terlalu besar. Kurangi nilainya.');
    }
    if (positive && number <= 0) {
      throw FormatException('$label harus lebih dari nol.');
    }
    // The calculation uses doubles; larger counts cannot represent every integer.
    if (integer && number > 9007199254740991) {
      throw FormatException(
        '$label terlalu besar untuk dihitung secara tepat.',
      );
    }
    return number;
  }

  double _readParameter(
    String key,
    String label, {
    bool positive = false,
    double? maximum,
  }) {
    final number = double.tryParse(_selectedFish![key].toString());
    if (number == null ||
        !number.isFinite ||
        number < 0 ||
        (positive && number == 0) ||
        (maximum != null && number > maximum)) {
      throw FormatException(
        'Parameter $label dari server tidak valid. '
        'Pilih komoditas lain atau coba muat ulang data.',
      );
    }
    return number;
  }

  void _hitungAnalisa() {
    if (!sessionActive || _savingHistory || _pendingHistory != null) return;
    if (_visitor) {
      _askLogin();
      return;
    }
    setState(() => _showResult = false);
    if (_selectedFish == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih komoditas terlebih dahulu.')),
      );
      return;
    }

    try {
      double luasKolam = _readInput(
        _luasKolamController.text,
        'Luas kolam',
        positive: true,
      );
      double jumlahBibit = _readInput(
        _jumlahBibitController.text,
        'Jumlah bibit',
        integer: true,
      );
      double hargaBibitPerEkor = _readInput(
        _hargaBibitController.text,
        'Harga bibit',
      );
      double biayaLainInput = _readInput(
        _biayaLainController.text,
        'Biaya operasional',
      );

      double fcr = _readParameter('fcr_ratio', 'FCR');
      double sr = _readParameter('survival_rate', 'SR (0–100%)', maximum: 100);
      double hargaPakan = _readParameter('feed_price_per_kg', 'harga pakan');
      double hargaJual = _readParameter('market_price_per_kg', 'harga jual');
      double maxPadat = _readParameter(
        'standard_density_per_m2',
        'kepadatan',
        positive: true,
      );

      const beratPerEkor = 0.1;
      final (
        density: kepadatanAktual,
        harvestKg: totalPanenKg,
        feedKg: totalPakanKg,
        seedCost: totalBiayaBibit,
        feedCost: totalBiayaPakan,
        capital: modalTotal,
        revenue: totalOmzet,
        profit: totalUntung,
      ) = calculateBusiness(
        area: luasKolam,
        seedCount: jumlahBibit,
        seedPrice: hargaBibitPerEkor,
        operatingCost: biayaLainInput,
        fcr: fcr,
        survivalPercent: sr,
        feedPrice: hargaPakan,
        salePrice: hargaJual,
        weightPerFishKg: beratPerEkor,
      );
      String status;
      Color warna;

      if (kepadatanAktual > maxPadat) {
        status =
            "BERISIKO TINGGI (Kepadatan ${kepadatanAktual.toStringAsFixed(0)} ekor/m²)";
        warna = SamuderaColors.orange;
      } else if (kepadatanAktual > (maxPadat * 0.8)) {
        status =
            "CUKUP PADAT (Kepadatan ${kepadatanAktual.toStringAsFixed(0)} ekor/m²)";
        warna = SamuderaColors.orange;
      } else {
        status =
            "IDEAL (Kepadatan ${kepadatanAktual.toStringAsFixed(0)} ekor/m²)";
        warna = SamuderaColors.green;
      }

      final now = DateTime.now();
      final commodity = _selectedFish!['name'].toString();
      final values = <Object>[
        commodity,
        luasKolam,
        jumlahBibit,
        hargaBibitPerEkor,
        biayaLainInput,
        fcr,
        sr,
        hargaPakan,
        hargaJual,
        maxPadat,
      ];
      final last = _lastValues;
      final repeated =
          last != null &&
          _lastCalculation != null &&
          now.difference(_lastCalculation!) < const Duration(seconds: 2) &&
          List.generate(
            values.length,
            (i) => values[i] == last[i],
          ).every((v) => v);
      setState(() {
        _estimasiPanenKg = totalPanenKg;
        _kebutuhanPakanKg = totalPakanKg;
        _biayaPakan = totalBiayaPakan;
        _biayaBibit = totalBiayaBibit;
        _biayaLain = biayaLainInput;
        _totalModal = modalTotal;
        _omzet = totalOmzet;
        _keuntungan = totalUntung;
        _statusKepadatan = status;
        _warnaStatusKepadatan = warna;
        _showResult = true;
      });
      if (!repeated) {
        final random = Random.secure();
        _lastValues = values;
        _lastCalculation = now;
        final timestamp = DateTime.fromMillisecondsSinceEpoch(
          now.millisecondsSinceEpoch,
          isUtc: true,
        );
        _pendingHistory = {
          'request_id': List.generate(
            16,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join(),
          'calculated_at': timestamp.toIso8601String(),
          'snapshot': {
            'commodity': commodity,
            'inputs': {
              'area_m2': luasKolam,
              'seed_count': jumlahBibit.toInt(),
              'seed_price': hargaBibitPerEkor,
              'operating_cost': biayaLainInput,
            },
            'assumptions': {
              'fcr': fcr,
              'survival_pct': sr,
              'feed_price_per_kg': hargaPakan,
              'sale_price_per_kg': hargaJual,
              'standard_density': maxPadat,
              'weight_per_fish_kg': beratPerEkor,
            },
            'results': {
              'density': kepadatanAktual,
              'density_status': status.startsWith('IDEAL')
                  ? 'ideal'
                  : status.startsWith('CUKUP')
                  ? 'dense'
                  : 'high_risk',
              'harvest_kg': totalPanenKg,
              'feed_kg': totalPakanKg,
              'seed_cost': totalBiayaBibit,
              'feed_cost': totalBiayaPakan,
              'capital': modalTotal,
              'revenue': totalOmzet,
              'profit': totalUntung,
            },
          },
        };
        unawaited(_saveHistory());
      }
    } on FormatException catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: Text(
          "Analisa Usaha",
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: const Color(0xFF009FE3),
        actions: [
          historyAction(() {
            if (!sessionActive) return;
            if (_visitor) return _askLogin();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => UsageHistoryScreen(
                  api: _apiService,
                  kind: UsageHistory.business,
                ),
              ),
            );
          }),
        ],
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Parameter Input",
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Text(
                      'Tanpa pemisah ribuan (contoh: 1000). '
                      'Gunakan koma untuk desimal (contoh: 12,5). '
                      'Jumlah bibit harus bilangan bulat. Luas harus lebih dari nol; biaya boleh nol.',
                    ),
                    const SizedBox(height: 15),

                    ReferenceListBuilder(
                      future: _fishList,
                      retry: () => _loadReference(_apiService.fetchFishTypes),
                      builder: (context, snapshot) {
                        if (!snapshot.hasData) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }

                        if (snapshot.data!.isEmpty) {
                          return const Text('Belum ada data ikan.');
                        }
                        return _protectInput(
                          DropdownButtonFormField<Map<String, dynamic>>(
                            decoration: InputDecoration(
                              labelText: "Pilih Komoditas",
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 15,
                                vertical: 15,
                              ),
                            ),
                            initialValue: _selectedFish,
                            items: snapshot.data!.map((fish) {
                              return DropdownMenuItem<Map<String, dynamic>>(
                                value: fish,
                                child: Text(fish['name']),
                              );
                            }).toList(),
                            onChanged: (value) {
                              setState(() {
                                _selectedFish = value;
                                _showResult = false;
                              });
                            },
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 15),

                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _luasKolamController,
                            readOnly: _visitor,
                            canRequestFocus: !_visitor,
                            onTap: _visitor ? _askLogin : null,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: "Luas Kolam",
                              hintText: "m²",
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              suffixText: "m²",
                            ),
                          ),
                        ),
                        const SizedBox(width: 15),
                        Expanded(
                          child: TextField(
                            controller: _jumlahBibitController,
                            readOnly: _visitor,
                            canRequestFocus: !_visitor,
                            onTap: _visitor ? _askLogin : null,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: "Jumlah Bibit",
                              hintText: "Ekor",
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              suffixText: "Ekor",
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 15),

                    TextField(
                      controller: _hargaBibitController,
                      readOnly: _visitor,
                      canRequestFocus: !_visitor,
                      onTap: _visitor ? _askLogin : null,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: "Harga Bibit per Ekor",
                        prefixText: "Rp ",
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 15),

                    TextField(
                      controller: _biayaLainController,
                      readOnly: _visitor,
                      canRequestFocus: !_visitor,
                      onTap: _visitor ? _askLogin : null,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: "Biaya Operasional (Listrik/Obat)",
                        prefixText: "Rp ",
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _savingHistory || _pendingHistory != null
                            ? null
                            : _hitungAnalisa,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF009FE3),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(
                          "HITUNG ANALISA",
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            if (_savingHistory) const Text('Menyimpan riwayat…'),
            if (_historyFailed) ...[
              Text(
                _retryHistoryAt != null
                    ? 'Riwayat belum tersimpan. Tunggu sebelum mencoba kembali.'
                    : 'Riwayat belum tersimpan. Hasil perhitungan tetap tersedia.',
              ),
              Wrap(
                children: [
                  TextButton(
                    onPressed: _retryHistoryAt != null ? null : _saveHistory,
                    child: const Text('Coba simpan lagi'),
                  ),
                  TextButton(
                    onPressed: _retryHistoryAt != null
                        ? null
                        : () => setState(() {
                            _pendingHistory = null;
                            _historyFailed = false;
                          }),
                    child: const Text('Lewati'),
                  ),
                ],
              ),
            ],

            if (_showResult) ...[
              Text(
                "Hasil Analisa",
                style: GoogleFonts.poppins(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 15,
                ),
                decoration: BoxDecoration(
                  color: _warnaStatusKepadatan.withAlpha(26),
                  border: Border.all(color: _warnaStatusKepadatan),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: _warnaStatusKepadatan),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _statusKepadatan,
                        style: GoogleFonts.poppins(
                          color: _warnaStatusKepadatan,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 15),

              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF8CC63F), Color(0xFF6A9E25)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: SamuderaColors.green.withAlpha(77),
                      blurRadius: 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Estimasi Keuntungan Bersih",
                          style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          formatRupiah(_keuntungan),
                          style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const Icon(
                      Icons.monetization_on,
                      color: Colors.white,
                      size: 36,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 15),

              Row(
                children: [
                  Expanded(
                    child: _buildInfoCard(
                      "Total Modal",
                      formatRupiah(_totalModal),
                      Icons.account_balance_wallet,
                      SamuderaColors.orange,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildInfoCard(
                      "Est. Omzet",
                      formatRupiah(_omzet),
                      Icons.store,
                      SamuderaColors.blue,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildInfoCard(
                      "Biaya Pakan",
                      formatRupiah(_biayaPakan),
                      Icons.restaurant,
                      SamuderaColors.orange,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildInfoCard(
                      "Biaya Bibit",
                      formatRupiah(_biayaBibit),
                      Icons.spa,
                      SamuderaColors.blue,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 20),

              Text(
                "Rincian Teknis",
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    _buildTechnicalRow(
                      "Biaya Operasional",
                      formatRupiah(_biayaLain),
                    ),
                    const Divider(),
                    _buildTechnicalRow(
                      "Total Pakan",
                      "${_kebutuhanPakanKg.toStringAsFixed(1)} Kg",
                    ),
                    const Divider(),
                    _buildTechnicalRow(
                      "Est. Panen",
                      "${_estimasiPanenKg.toStringAsFixed(1)} Kg",
                    ),
                    const Divider(),
                    _buildTechnicalRow("FCR", "${_selectedFish!['fcr_ratio']}"),
                    const Divider(),
                    _buildTechnicalRow(
                      "SR",
                      "${_selectedFish!['survival_rate']}%",
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard(
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.withAlpha(26)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 10),
          Text(
            title,
            style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey[600]),
          ),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTechnicalRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.poppins(color: Colors.grey[700], fontSize: 13),
          ),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}
