import '../../domain/exercise_book.dart';
import '../../domain/exercise_library.dart';

/// How to do an exercise well: a few short cues and the usual mistakes.
class ExerciseGuide {
  const ExerciseGuide({required this.cues, required this.mistakes});

  /// Three or four how-to cues, in the order you'd do them.
  final List<String> cues;

  /// Two mistakes people often make.
  final List<String> mistakes;
}

/// The guide for [exercise]: the library match's, or general advice for
/// names the library doesn't know. With [book], your exercises come first:
/// one of yours has the guide of the built-in one it moves like.
ExerciseGuide guideFor(String exercise, {ExerciseBook? book}) {
  if (book != null) {
    final figure = book.find(exercise)?.figure;
    return (figure == null ? null : exerciseGuides[figure]) ?? genericGuide;
  }
  final info = guessExercise(exercise);
  return (info == null ? null : exerciseGuides[info.name]) ?? genericGuide;
}

/// Advice that holds for any exercise.
const genericGuide = ExerciseGuide(
  cues: [
    'Warm up for a few minutes first.',
    'Move slowly and under control.',
    'Breathe steadily all the way through.',
    'Stop if anything hurts.',
  ],
  mistakes: ['Rushing through the reps.', 'Holding your breath.'],
);

/// Every library exercise's guide, by its name in the library.
const exerciseGuides = <String, ExerciseGuide>{
  // Chest.
  'Bench press': ExerciseGuide(
    cues: [
      'Feet flat, shoulder blades pulled back and down.',
      'Lower the bar to mid-chest, elbows about 45° from your sides.',
      'Press up and slightly back over your shoulders.',
      'Keep your hips on the bench the whole time.',
    ],
    mistakes: ['Bouncing the bar off your chest.', 'Flaring the elbows straight out to the sides.'],
  ),
  'Dumbbell bench press': ExerciseGuide(
    cues: [
      'Start with the dumbbells over your shoulders, palms forward.',
      'Lower slowly until your elbows are just below the bench.',
      'Press up and in without knocking the weights together.',
      'Keep your shoulder blades pinned to the bench.',
    ],
    mistakes: ['Lowering too far and straining the shoulders.', 'Letting the wrists bend back under the weight.'],
  ),
  'Incline dumbbell press': ExerciseGuide(
    cues: [
      'Set the bench to about 30°.',
      'Lower the weights to your upper chest, elbows slightly tucked.',
      'Press up over your shoulders.',
      'Keep your back against the pad.',
    ],
    mistakes: ['Setting the bench so steep it becomes a shoulder press.', 'Arching the lower back off the bench.'],
  ),
  'Close-grip bench press': ExerciseGuide(
    cues: [
      'Grip the bar about shoulder width apart.',
      'Keep your elbows close to your sides as you lower.',
      'Touch your lower chest, then press up.',
      'Finish with your arms straight.',
    ],
    mistakes: ['Gripping so narrow that the wrists bend.', 'Letting the elbows flare out wide.'],
  ),
  'Chest fly': ExerciseGuide(
    cues: [
      'Keep a soft, fixed bend in your elbows.',
      'Open your arms until you feel a stretch across your chest.',
      'Bring your hands together in a wide hugging arc.',
      'Squeeze your chest for a moment in the middle.',
    ],
    mistakes: ['Bending and straightening the elbows, turning it into a press.', 'Going so heavy the shoulders roll forward.'],
  ),
  'Push-ups': ExerciseGuide(
    cues: [
      'Hands just wider than your shoulders, body in one straight line.',
      'Brace your stomach and squeeze your glutes.',
      'Lower until your chest is close to the floor.',
      'Push the floor away to come back up.',
    ],
    mistakes: ['Letting the hips sag or pike up.', 'Flaring the elbows straight out to the sides.'],
  ),
  'Dips': ExerciseGuide(
    cues: [
      'Start with straight arms and your shoulders down.',
      'Lean forward a little and lower until your upper arms are level.',
      'Press back up without snapping the elbows straight.',
      'Keep it slow and controlled.',
    ],
    mistakes: ['Dropping too deep and straining the shoulders.', 'Shrugging the shoulders up to your ears.'],
  ),

  // Back.
  'Deadlift': ExerciseGuide(
    cues: [
      'Stand with the bar over the middle of your feet.',
      'Hinge down, grip the bar and lift your chest so your back is flat.',
      'Push the floor away, keeping the bar close to your legs.',
      'Stand tall at the top, then lower it the same way.',
    ],
    mistakes: ['Rounding the lower back.', 'Letting the bar drift away from your body.'],
  ),
  'Romanian deadlift': ExerciseGuide(
    cues: [
      'Start standing, knees soft, the bar against your thighs.',
      'Push your hips back as the bar slides down your legs.',
      'Stop when you feel a strong stretch in your hamstrings.',
      'Drive your hips forward to stand back up.',
    ],
    mistakes: ['Bending the knees into a squat.', 'Rounding the back to reach lower.'],
  ),
  'Pull-ups': ExerciseGuide(
    cues: [
      'Hang with straight arms, hands a little wider than your shoulders.',
      'Pull your shoulder blades down first.',
      'Drive your elbows down until your chin is over the bar.',
      'Lower all the way with control.',
    ],
    mistakes: ['Kicking or swinging to get up.', 'Doing half reps without straightening the arms.'],
  ),
  'Lat pulldown': ExerciseGuide(
    cues: [
      'Grip the bar a little wider than your shoulders.',
      'Sit tall with your thighs under the pad.',
      'Pull the bar to your upper chest, elbows driving down.',
      'Let it rise slowly until your arms are straight.',
    ],
    mistakes: ['Leaning far back and pulling with your body weight.', 'Pulling the bar behind your neck.'],
  ),
  'Seated cable row': ExerciseGuide(
    cues: [
      'Sit tall with a slight bend in your knees.',
      'Pull the handle to your lower ribs.',
      'Squeeze your shoulder blades together at the end.',
      'Let your arms straighten without rounding forward.',
    ],
    mistakes: ['Rocking the whole body back and forth.', 'Shrugging the shoulders as you pull.'],
  ),
  'Dumbbell row': ExerciseGuide(
    cues: [
      'One hand and knee on the bench, back flat.',
      'Let the dumbbell hang straight down.',
      'Pull it toward your hip, elbow close to your side.',
      'Lower slowly until your arm is straight.',
    ],
    mistakes: ['Twisting the body to lift the weight.', 'Pulling toward the shoulder instead of the hip.'],
  ),
  'Barbell row': ExerciseGuide(
    cues: [
      'Hinge forward with a flat back and soft knees.',
      'Hold the bar just wider than your shoulders.',
      'Pull it to your lower ribs.',
      'Lower it with control, keeping your back flat.',
    ],
    mistakes: ['Standing up a little taller with every rep.', 'Jerking the weight up with the hips.'],
  ),
  'Back extension': ExerciseGuide(
    cues: [
      'Set the pad just below your hip bones.',
      'Lower your upper body with a straight back.',
      'Rise until your body is in a straight line.',
      'Move slowly and squeeze your glutes at the top.',
    ],
    mistakes: ['Swinging up and arching past straight.', 'Rounding the back at the bottom.'],
  ),

  // Shoulders.
  'Overhead press': ExerciseGuide(
    cues: [
      'Start with the bar on your upper chest, hands just outside your shoulders.',
      'Brace your stomach and squeeze your glutes.',
      'Press straight up, moving your head back out of the way.',
      'Finish with the bar over the middle of your feet.',
    ],
    mistakes: ['Leaning back to get the bar up.', 'Pressing the bar out in front instead of straight up.'],
  ),
  'Arnold press': ExerciseGuide(
    cues: [
      'Start with the dumbbells in front of your face, palms toward you.',
      'Turn your palms forward as you press up.',
      'Finish with your arms straight overhead.',
      'Reverse the turn on the way down.',
    ],
    mistakes: ['Rushing the turn and losing control.', 'Arching the lower back to finish the press.'],
  ),
  'Lateral raise': ExerciseGuide(
    cues: [
      'Stand tall with a slight bend in your elbows.',
      'Raise the dumbbells out to the sides.',
      'Stop at shoulder height.',
      'Lower slowly, taking about 2 s.',
    ],
    mistakes: ['Swinging the weights up with your body.', 'Shrugging your shoulders toward your ears.'],
  ),
  'Front raise': ExerciseGuide(
    cues: [
      'Hold the dumbbells in front of your thighs.',
      'Raise them forward to shoulder height.',
      'Keep your arms almost straight.',
      'Lower slowly.',
    ],
    mistakes: ['Leaning back to swing the weight up.', 'Lifting higher than your shoulders.'],
  ),
  'Rear delt fly': ExerciseGuide(
    cues: [
      'Hinge forward until your chest is nearly level with the floor.',
      'Let the dumbbells hang with a soft bend in your elbows.',
      'Raise them out to the sides, leading with your elbows.',
      'Pause, then lower slowly.',
    ],
    mistakes: ['Lifting with your back instead of your shoulders.', 'Using momentum to swing the weights.'],
  ),
  'Face pull': ExerciseGuide(
    cues: [
      'Set the rope at about head height.',
      'Pull it toward your face, hands ending beside your ears.',
      'Keep your elbows high.',
      'Return slowly until your arms are straight.',
    ],
    mistakes: ['Pulling down toward your chest.', 'Leaning back to move more weight.'],
  ),
  'Upright row': ExerciseGuide(
    cues: [
      'Hold the bar about shoulder width apart.',
      'Lift it close to your body, elbows leading.',
      'Stop when your elbows reach shoulder height.',
      'Lower slowly.',
    ],
    mistakes: ['Lifting the elbows above your shoulders.', 'Using a grip so narrow it pinches the shoulders.'],
  ),
  'Shrugs': ExerciseGuide(
    cues: [
      'Stand tall holding the weight at arm’s length.',
      'Lift your shoulders straight up toward your ears.',
      'Hold for a moment at the top.',
      'Lower all the way down.',
    ],
    mistakes: ['Rolling your shoulders in circles.', 'Bending your elbows to help.'],
  ),

  // Legs.
  'Back squat': ExerciseGuide(
    cues: [
      'Bar on your upper back, feet about shoulder width apart.',
      'Brace, then sit down between your hips and heels.',
      'Keep your knees in line with your toes.',
      'Stand up by pushing the floor away.',
    ],
    mistakes: ['Letting the knees cave inward.', 'Lifting your heels off the floor.'],
  ),
  'Front squat': ExerciseGuide(
    cues: [
      'Rest the bar on the front of your shoulders, elbows high.',
      'Keep your chest up as you sit down.',
      'Go as low as you can with a straight back.',
      'Drive up through your whole foot.',
    ],
    mistakes: ['Dropping the elbows so the bar rolls forward.', 'Rounding the upper back.'],
  ),
  'Goblet squat': ExerciseGuide(
    cues: [
      'Hold one dumbbell upright against your chest.',
      'Sit down between your heels, chest tall.',
      'Let your elbows reach inside your knees.',
      'Stand up by pushing through your whole foot.',
    ],
    mistakes: ['Letting the weight pull you forward.', 'Rising onto your toes.'],
  ),
  'Bodyweight squats': ExerciseGuide(
    cues: [
      'Feet shoulder width apart, toes turned out a little.',
      'Reach your arms forward as you sit down.',
      'Go as low as is comfortable with a flat back.',
      'Stand all the way up.',
    ],
    mistakes: ['Letting the knees cave inward.', 'Rushing through short, bouncy reps.'],
  ),
  'Leg press': ExerciseGuide(
    cues: [
      'Feet flat in the middle of the platform, shoulder width apart.',
      'Lower until your knees bend to about 90°.',
      'Push through your heels to straighten your legs.',
      'Keep your lower back against the pad.',
    ],
    mistakes: ['Snapping the knees straight at the top.', 'Lowering so far that your hips lift off the seat.'],
  ),
  'Lunges': ExerciseGuide(
    cues: [
      'Step forward with a long stride.',
      'Lower until both knees bend to about 90°.',
      'Keep your front knee over your ankle.',
      'Push through your front heel to stand.',
    ],
    mistakes: ['Letting the front knee cave inward.', 'Taking too short a step.'],
  ),
  'Bulgarian split squat': ExerciseGuide(
    cues: [
      'Rest your back foot on a bench behind you.',
      'Lower straight down until your front thigh is nearly level.',
      'Keep your chest up.',
      'Push through your front foot to rise.',
    ],
    mistakes: ['Standing too close to the bench.', 'Pushing up with the back leg.'],
  ),
  'Step-ups': ExerciseGuide(
    cues: [
      'Place your whole foot on the box.',
      'Push through that heel to stand up tall.',
      'Step down with control.',
      'Finish all reps on one leg, then switch.',
    ],
    mistakes: ['Pushing off the floor with the back foot.', 'Using a box so high that your hips twist.'],
  ),
  'Leg extension': ExerciseGuide(
    cues: [
      'Line your knees up with the machine’s pivot.',
      'Straighten your legs fully.',
      'Pause at the top.',
      'Lower slowly.',
    ],
    mistakes: ['Swinging the weight up.', 'Lifting your hips off the seat.'],
  ),
  'Leg curl': ExerciseGuide(
    cues: [
      'Set the pad just above your heels.',
      'Curl your heels toward your glutes.',
      'Squeeze at the top.',
      'Lower slowly until your legs are straight.',
    ],
    mistakes: ['Lifting your hips off the pad.', 'Letting the weight drop on the way down.'],
  ),
  'Glute bridge': ExerciseGuide(
    cues: [
      'Lie on your back, knees bent, feet flat near your hips.',
      'Push through your heels to lift your hips.',
      'Squeeze your glutes at the top, body in a straight line.',
      'Lower slowly.',
    ],
    mistakes: ['Arching the lower back to go higher.', 'Pushing through your toes.'],
  ),
  'Hip thrust': ExerciseGuide(
    cues: [
      'Upper back on a bench, bar across your hips.',
      'Feet flat, about shoulder width apart.',
      'Drive your hips up until your thighs are level.',
      'Tuck your chin and squeeze your glutes at the top.',
    ],
    mistakes: ['Arching the lower back at the top.', 'Placing your feet too far away.'],
  ),
  'Calf raise': ExerciseGuide(
    cues: [
      'Stand tall on the balls of your feet.',
      'Rise as high as you can onto your toes.',
      'Pause at the top.',
      'Lower your heels slowly.',
    ],
    mistakes: ['Bouncing through quick, short reps.', 'Bending your knees to help.'],
  ),

  // Arms.
  'Bicep curl': ExerciseGuide(
    cues: [
      'Stand tall with your elbows at your sides.',
      'Curl the weights up, palms facing up.',
      'Squeeze at the top.',
      'Lower slowly until your arms are straight.',
    ],
    mistakes: ['Swinging your body to lift the weight.', 'Letting your elbows drift forward.'],
  ),
  'Hammer curl': ExerciseGuide(
    cues: [
      'Hold the dumbbells with your palms facing in.',
      'Keep your elbows by your sides.',
      'Curl up without turning your wrists.',
      'Lower slowly.',
    ],
    mistakes: ['Swinging the weights.', 'Cutting the lowering short.'],
  ),
  'Preacher curl': ExerciseGuide(
    cues: [
      'Rest the backs of your arms flat on the pad.',
      'Curl the weight up toward your shoulders.',
      'Squeeze at the top.',
      'Lower until your arms are nearly straight.',
    ],
    mistakes: ['Lifting your elbows off the pad.', 'Dropping fast into a locked elbow.'],
  ),
  'Triceps pushdown': ExerciseGuide(
    cues: [
      'Stand tall with your elbows pinned to your sides.',
      'Push the handle down until your arms are straight.',
      'Pause at the bottom.',
      'Let it rise only until your forearms are level.',
    ],
    mistakes: ['Letting your elbows drift forward.', 'Leaning over the handle to push with your body.'],
  ),
  'Skull crusher': ExerciseGuide(
    cues: [
      'Lie on a bench with the bar over your shoulders.',
      'Bend only at the elbows to lower it toward your forehead.',
      'Keep your upper arms still.',
      'Press back to straight arms.',
    ],
    mistakes: ['Flaring your elbows out wide.', 'Letting your upper arms swing back and forth.'],
  ),
  'Overhead triceps extension': ExerciseGuide(
    cues: [
      'Hold one dumbbell overhead with both hands.',
      'Lower it behind your head by bending your elbows.',
      'Keep your elbows pointing up.',
      'Straighten your arms to lift it back up.',
    ],
    mistakes: ['Letting your elbows flare out.', 'Arching your lower back.'],
  ),

  // Core.
  'Plank': ExerciseGuide(
    cues: [
      'Forearms under your shoulders, body in one straight line.',
      'Brace your stomach and squeeze your glutes.',
      'Look at the floor just ahead of your hands.',
      'Breathe steadily.',
    ],
    mistakes: ['Letting your hips sag toward the floor.', 'Lifting your hips high to make it easier.'],
  ),
  'Side plank': ExerciseGuide(
    cues: [
      'Hand or elbow under your shoulder, feet stacked.',
      'Lift your hips until your body is in a straight line.',
      'Keep your hips facing forward, not rolling.',
      'Breathe steadily.',
    ],
    mistakes: ['Letting your hips drop.', 'Letting your top shoulder roll forward.'],
  ),
  'Crunches': ExerciseGuide(
    cues: [
      'Lie on your back with your knees bent.',
      'Curl your shoulders off the floor, ribs toward hips.',
      'Keep your lower back on the floor.',
      'Lower slowly.',
    ],
    mistakes: ['Pulling on your neck.', 'Sitting all the way up with momentum.'],
  ),
  'Hanging leg raise': ExerciseGuide(
    cues: [
      'Hang from the bar with straight arms.',
      'Raise your legs together until they’re level with your hips.',
      'Curl your hips up a little at the top.',
      'Lower slowly without swinging.',
    ],
    mistakes: ['Swinging your body to lift your legs.', 'Dropping your legs quickly.'],
  ),
  'Russian twist': ExerciseGuide(
    cues: [
      'Sit leaning back with your knees bent.',
      'Hold the weight in front of your chest.',
      'Turn your shoulders from side to side.',
      'Keep your chest lifted and back straight.',
    ],
    mistakes: ['Moving only your arms, not your body.', 'Rounding your back.'],
  ),
  'Ab wheel': ExerciseGuide(
    cues: [
      'Kneel with the wheel under your shoulders.',
      'Roll forward slowly, stomach braced.',
      'Go only as far as you can with a flat back.',
      'Pull back by tightening your stomach.',
    ],
    mistakes: ['Letting your lower back sag.', 'Rolling out further than you can control.'],
  ),
  'Dead bug': ExerciseGuide(
    cues: [
      'Lie on your back, arms up, knees over your hips.',
      'Press your lower back into the floor.',
      'Slowly reach one arm and the opposite leg away.',
      'Return, then switch sides.',
    ],
    mistakes: ['Letting your lower back arch off the floor.', 'Moving too fast.'],
  ),
  'Mountain climbers': ExerciseGuide(
    cues: [
      'Start in a high plank, hands under your shoulders.',
      'Drive one knee toward your chest.',
      'Switch legs quickly, like running in place.',
      'Keep your hips level.',
    ],
    mistakes: ['Bouncing your hips up and down.', 'Letting your shoulders drift behind your hands.'],
  ),

  // Full body.
  'Kettlebell swing': ExerciseGuide(
    cues: [
      'Hinge back with a flat back, the bell between your legs.',
      'Snap your hips forward to swing the bell up.',
      'Let it float to chest height, arms relaxed.',
      'Hinge again as it swings back down.',
    ],
    mistakes: ['Squatting instead of hinging.', 'Lifting the bell with your arms.'],
  ),
  'Power clean': ExerciseGuide(
    cues: [
      'Start like a deadlift, the bar over the middle of your feet.',
      'Pull steadily past your knees, then jump hard.',
      'Pull yourself under the bar and catch it on your shoulders.',
      'Stand up tall.',
    ],
    mistakes: ['Pulling with your arms too early.', 'Catching the bar with low elbows.'],
  ),
  'Thrusters': ExerciseGuide(
    cues: [
      'Hold the bar on the front of your shoulders.',
      'Squat down with your chest up.',
      'Drive up and press the bar overhead in one move.',
      'Bring it back to your shoulders as you sit into the next rep.',
    ],
    mistakes: ['Pressing before your legs finish driving.', 'Letting your elbows drop in the squat.'],
  ),
  'Burpees': ExerciseGuide(
    cues: [
      'Squat down and place your hands on the floor.',
      'Jump your feet back into a plank.',
      'Jump your feet back in.',
      'Jump up, reaching your arms overhead.',
    ],
    mistakes: ['Letting your hips sag in the plank.', 'Landing hard on stiff legs.'],
  ),
  "Farmer's walk": ExerciseGuide(
    cues: [
      'Pick up a heavy weight in each hand.',
      'Stand tall, shoulders back and down.',
      'Walk with short, steady steps.',
      'Keep your stomach braced.',
    ],
    mistakes: ['Leaning to one side.', 'Letting your shoulders round forward.'],
  ),
  'Stretching': ExerciseGuide(
    cues: [
      'Ease into each stretch slowly.',
      'Hold each one for about 30 s.',
      'Breathe out as you relax a little deeper.',
      'Stop at a gentle pull, never pain.',
    ],
    mistakes: ['Bouncing in the stretch.', 'Holding your breath.'],
  ),

  // Cardio.
  'Running': ExerciseGuide(
    cues: [
      'Run tall with a slight lean forward.',
      'Land softly under your body, not out in front.',
      'Keep your arms relaxed, swinging forward and back.',
      'Go at a pace where you can still say a few words.',
    ],
    mistakes: ['Overstriding and landing on your heel far ahead.', 'Starting too fast.'],
  ),
  'Brisk walk': ExerciseGuide(
    cues: [
      'Walk tall, eyes ahead.',
      'Swing your arms naturally.',
      'Roll from heel to toe.',
      'Walk fast enough to breathe a little harder.',
    ],
    mistakes: ['Looking down at the ground or your phone.', 'Taking overly long strides.'],
  ),
  'Cycling': ExerciseGuide(
    cues: [
      'Set the saddle so your knee is slightly bent at the bottom.',
      'Push smoothly round the whole pedal circle.',
      'Keep your upper body relaxed.',
      'Use an easier gear to keep a steady pace.',
    ],
    mistakes: ['A saddle so low it strains your knees.', 'Gripping the bars tightly.'],
  ),
  'Rowing machine': ExerciseGuide(
    cues: [
      'Push with your legs first.',
      'Then lean back a little and pull the handle to your lower ribs.',
      'Return arms, then body, then bend your knees.',
      'Keep each stroke smooth and steady.',
    ],
    mistakes: ['Pulling with your arms before your legs push.', 'Rounding your back at the front.'],
  ),
  'Swimming': ExerciseGuide(
    cues: [
      'Keep your body long and flat near the surface.',
      'Reach forward and pull the water back past your hip.',
      'Breathe by turning your head to the side.',
      'Kick from the hips with relaxed legs.',
    ],
    mistakes: ['Lifting your head forward to breathe.', 'Kicking from the knees.'],
  ),
  'Jump rope': ExerciseGuide(
    cues: [
      'Keep your elbows close and turn the rope with your wrists.',
      'Jump just high enough to clear the rope.',
      'Land softly on the balls of your feet.',
      'Stay tall and relaxed.',
    ],
    mistakes: ['Jumping too high.', 'Swinging the rope with your whole arm.'],
  ),
  'Stair climber': ExerciseGuide(
    cues: [
      'Stand tall, holding the rails lightly.',
      'Put your whole foot on each step.',
      'Push through your heels.',
      'Keep a steady pace.',
    ],
    mistakes: ['Leaning your weight on the rails.', 'Hunching over the machine.'],
  ),
  'Elliptical': ExerciseGuide(
    cues: [
      'Stand tall with your feet flat on the pedals.',
      'Push and pull the handles in time with your legs.',
      'Keep a smooth, steady rhythm.',
      'Add resistance rather than rushing.',
    ],
    mistakes: ['Leaning on the handles.', 'Rising onto your toes.'],
  ),
  'HIIT intervals': ExerciseGuide(
    cues: [
      'Warm up for a few minutes first.',
      'Work hard for the whole interval, then rest fully.',
      'Land softly with your knees a little bent.',
      'Stop the round if your form starts to slip.',
    ],
    mistakes: ['Skipping the warm-up.', 'Pushing on when your form breaks down.'],
  ),
};
