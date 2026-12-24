import 'package:material_ui/material_ui.dart';

import '../../domain/exercise_book.dart';
import 'masters_controller.dart';

/// The exercises as [context] should see them: the library with your
/// exercises from Masters, or the library alone where Masters is not around
/// (as in some tests). With [listen], [context] is built again when your
/// exercises change.
ExerciseBook exercisesOf(BuildContext context, {bool listen = true}) =>
    (listen ? MastersScope.maybeWatch(context) : MastersScope.maybeOf(context))?.exerciseBook ??
    ExerciseBook.builtIn;
