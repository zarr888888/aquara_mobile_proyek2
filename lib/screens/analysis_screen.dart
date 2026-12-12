import '../widgets/samudera_theme.dart';
import '../widgets/reference_list_builder.dart';
import '../services/api_result.dart';
import '../services/session_service.dart';
import '../widgets/session_boundary.dart';
import '../widgets/visitor_access.dart';
import 'package:flutter/material.dart';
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
      String namaIkan = widget.autoFishName!.toLowerCase();
      String hargaBibitOtomatis = "0";

      if (namaIkan.contains("lele")) {
        hargaBibitOtomatis = "200";
      } else if (namaIkan.contains("nila")) {
        hargaBibitOtomatis = "500";
      } else if (namaIkan.contains("mas")) {
        hargaBibitOtomatis = "1000";
      } else if (namaIkan.contains("gurame")) {
        hargaBibitOtomatis = "2500";
      } else if (namaIkan.contains("patin")) {
        hargaBibitOtomatis = "800";
      } else if (namaIkan.contains("mujair")) {
        hargaBibitOtomatis = "400";
      } else if (namaIkan.contains("bawal")) {
        hargaBibitOtomatis = "300";
      } else if (namaIkan.contains("sidat")) {
        hargaBibitOtomatis = "10000";
      } else {
        hargaBibitOtomatis = "500";
      }

      _hargaBibitController.text = hargaBibitOtomatis;
    }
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

      double kepadatanAktual = jumlahBibit / luasKolam;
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

      double ikanHidup = jumlahBibit * (sr / 100);
      double beratPerEkor = 0.1;
      double totalPanenKg = ikanHidup * beratPerEkor;
      double totalPakanKg = totalPanenKg * fcr;

      double totalBiayaBibit = jumlahBibit * hargaBibitPerEkor;
      double totalBiayaPakan = totalPakanKg * hargaPakan;
      double modalTotal = totalBiayaBibit + totalBiayaPakan + biayaLainInput;

      double totalOmzet = totalPanenKg * hargaJual;
      double totalUntung = totalOmzet - modalTotal;

      if (![
        kepadatanAktual,
        totalPanenKg,
        totalPakanKg,
        totalBiayaBibit,
        totalBiayaPakan,
        modalTotal,
        totalOmzet,
        totalUntung,
      ].every((v) => v.isFinite)) {
        throw const FormatException(
          'Nilai terlalu besar untuk dihitung. Kurangi input atau periksa parameter komoditas.',
        );
      }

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
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: const Color(0xFF009FE3),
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
                        onPressed: _hitungAnalisa,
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
                  color: _warnaStatusKepadatan.withOpacity(0.1),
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
                      color: SamuderaColors.green.withOpacity(0.3),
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
        border: Border.all(color: Colors.grey.withOpacity(0.1)),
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
