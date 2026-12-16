part of 'harvest_screen.dart';

class _PhotoSection extends StatelessWidget {
  const _PhotoSection({required this.state});

  final HarvestFormState state;

  Future<void> _pickPhoto(BuildContext context, ImageSource source) async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(
      source: source,
      imageQuality: 80,
      maxWidth: 1920,
    );
    if (pickedFile != null && context.mounted) {
      context.read<HarvestBloc>().add(
        AddHarvestPhoto(photoPath: pickedFile.path),
      );
    }
  }

  void _showSourceSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (bottomSheetContext) {
        return Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [kHomeSurface, kHomeBg, kHomeBg],
            ),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(color: kHomeBorderBlue.withValues(alpha: 0.5)),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: kHomeBorderBlue.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 6),
                ListTile(
                  leading: const Icon(
                    Icons.camera_alt_rounded,
                    color: kHomeBlueLight,
                  ),
                  title: const Text(
                    'Chụp ảnh',
                    style: TextStyle(color: CrabSenseColors.textPrimary),
                  ),
                  onTap: () {
                    Navigator.pop(bottomSheetContext);
                    _pickPhoto(context, ImageSource.camera);
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.photo_library_rounded,
                    color: kHomeBlueLight,
                  ),
                  title: const Text(
                    'Chọn từ thư viện',
                    style: TextStyle(color: CrabSenseColors.textPrimary),
                  ),
                  onTap: () {
                    Navigator.pop(bottomSheetContext);
                    _pickPhoto(context, ImageSource.gallery);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 84,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: state.photoPaths.length + (state.photosAtLimit ? 0 : 1),
            itemBuilder: (context, index) {
              if (index < state.photoPaths.length) {
                return _PhotoThumbnail(
                  path: state.photoPaths[index],
                  index: index,
                );
              }

              return InkWell(
                onTap: () => _showSourceSheet(context),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: kHomeBg.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kHomeBlue.withValues(alpha: 0.5)),
                    boxShadow: [
                      BoxShadow(
                        color: kHomeBlue.withValues(alpha: 0.2),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.add_a_photo_outlined,
                        color: kHomeBlueLight,
                        size: 24,
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Thêm ảnh',
                        style: TextStyle(color: kHomePrimaryDark, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PhotoThumbnail extends StatelessWidget {
  const _PhotoThumbnail({required this.path, required this.index});

  final String path;
  final int index;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8.0),
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: LocalFileImage(
              path: path,
              width: 80,
              height: 80,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                width: 80,
                height: 80,
                color: kHomeSurface,
                child: const Icon(
                  Icons.broken_image_outlined,
                  color: CrabSenseColors.textSecondary,
                ),
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: GestureDetector(
              onTap: () => context.read<HarvestBloc>().add(
                RemoveHarvestPhoto(index: index),
              ),
              child: Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(
                  color: CrabSenseColors.error,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.close_rounded,
                  color: Colors.white,
                  size: 14,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Submit Button
// ─────────────────────────────────────────────────────────────────────────────

class _SubmitButton extends StatelessWidget {
  const _SubmitButton({
    required this.state,
    required this.sizeConfigVersion,
    required this.operatorId,
    required this.operatorName,
    this.userRole,
  });

  final HarvestFormState state;
  final int? sizeConfigVersion;
  final String operatorId;
  final String operatorName;
  final UserRole? userRole;

  @override
  Widget build(BuildContext context) {
    final hasPermission =
        userRole == UserRole.farmStaff || userRole == UserRole.farmManager;

    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed:
            (!hasPermission ||
                state.isSubmitting ||
                (!state.keepRaising && sizeConfigVersion == null))
            ? null
            : () {
                context.read<HarvestBloc>().add(
                  SubmitHarvest(
                    sizeConfigVersion: sizeConfigVersion,
                    operatorId: operatorId,
                    operatorName: operatorName,
                    userRole: userRole,
                  ),
                );
              },
        style: ElevatedButton.styleFrom(
          backgroundColor: kHomeBlue,
          foregroundColor: Colors.white,
          disabledBackgroundColor: kHomeSurface,
          disabledForegroundColor: CrabSenseColors.textDisabled,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          elevation: 6,
          shadowColor: kHomeBlue.withValues(alpha: 0.6),
        ),
        child: state.isSubmitting
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2.5,
                ),
              )
            : Text(
                state.keepRaising ? 'Ghi nhận nuôi tiếp' : 'Ghi nhận thu hoạch',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
      ),
    );
  }
}
