import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/api_config.dart';
import '../../config/theme.dart';
import '../../core/api_client.dart';
import '../../core/auth_state.dart';
import '../../core/error_handler.dart';

/// Lesson path statuses: a lesson is 'completed' if the server/local list has it, otherwise
/// 'in_progress' when it is the first lesson or the previous one is completed, else 'locked'.
@visibleForTesting
List<String> computeLessonStatuses(List<String> orderedIds, Iterable<String> completed) {
  final done = completed.toSet();
  return [
    for (int i = 0; i < orderedIds.length; i++)
      done.contains(orderedIds[i])
          ? 'completed'
          : ((i == 0 || done.contains(orderedIds[i - 1])) ? 'in_progress' : 'locked'),
  ];
}

class _QuizQuestion {
  final String question;
  final Map<String, String> options;
  final String correctKey;
  final String tip;

  const _QuizQuestion({
    required this.question,
    required this.options,
    required this.correctKey,
    required this.tip,
  });
}

class _MiniGameSpec {
  final String id;
  final String title;
  final String icon;
  final int baseXp;
  final Color color;
  final String desc;
  final List<_QuizQuestion> questions;

  const _MiniGameSpec({
    required this.id,
    required this.title,
    required this.icon,
    required this.baseXp,
    required this.color,
    required this.desc,
    required this.questions,
  });
}

const Map<String, String> _optionArabicLetters = {
  'A': 'أ',
  'B': 'ب',
  'C': 'ج',
  'D': 'د',
};

/// All 11 mini-games with exact question counts and answer keys synchronized with backend `services/games.py`.
const List<_MiniGameSpec> _miniGamesCatalog = [
  // gm1: answer_key = ["B", "A", "C", "A", "B"]
  _MiniGameSpec(
    id: 'gm1',
    title: 'محاكي التسوق الذكي (Shopping Simulator)',
    icon: '🛒',
    baseXp: 60,
    color: AppTheme.navy,
    desc: 'معاك ميزانية محددة.. اشترِ احتياجاتك دون تجاوز الميزانية.',
    questions: [
      _QuizQuestion(
        question: 'ميزانيتك 100 ج.م، وتحتاج شراء حليب (30 ج) وخبز (20 ج) وهناك لعبة بـ 70 ج.م. ماذا تفعل؟',
        options: {
          'A': 'أشتري اللعبة فقط وأترك الطعام',
          'B': 'أشتري الحليب والخبز (50 ج.م) وأوفر الباقي',
          'C': 'أستلف 20 ج.م لأشتري كل شيء',
        },
        correctKey: 'B',
        tip: 'الاحتياجات الأساسية أولاً! تبقى معك 50 ج.م يمكنك ادخارها لهدفك.',
      ),
      _QuizQuestion(
        question: 'قبل الذهاب للسوبرماركت لشراء مستلزمات المدرسة، ما هي أذكى خطوة؟',
        options: {
          'A': 'كتابة قائمة بالاحتياجات ومقارنة الأسعار',
          'B': 'الشراء العشوائي لأي منتج ملون يعجبني',
          'C': 'أخذ كل مدخرات الحصالة معي لصرفها كلها',
        },
        correctKey: 'A',
        tip: 'قائمة التسوق تحميك من الشراء الاندفاعي وتوفر فلوسك!',
      ),
      _QuizQuestion(
        question: 'وجدت نفس علبة العصير في محل بـ 18 ج.م وفي محل آخر بـ 14 ج.م بنفس الجودة والصلاحية. ماذا تختار؟',
        options: {
          'A': 'أشتري الأغلى لأن سعرها أعلى',
          'B': 'أشتري الاثنتين معاً بدون حاجة',
          'C': 'أشتري العلبة بـ 14 ج.م وأوفر 4 ج.م',
        },
        correctKey: 'C',
        tip: 'مقارنة الأسعار لنفس الجودة تجعل مصروفك يدوم أطول!',
      ),
      _QuizQuestion(
        question: 'وصلت للكاشير ولاحظت أن إجمالي المشتريات 120 ج.م وميزانيتك 100 ج.م فقط:',
        options: {
          'A': 'أعيد غرضاً غير ضروري لتبقى الفاتورة ضمن 100 ج.م',
          'B': 'أغضب وأترك المحل بدون شراء الاحتياجات',
          'C': 'أشتري حلوى إضافية لزيادة الفاتورة',
        },
        correctKey: 'A',
        tip: 'الالتزام بالميزانية المحددة مهارة الأبطال الماليين!',
      ),
      _QuizQuestion(
        question: 'أثناء التسوق، لماذا يجب فحص تاريخ الصلاحية قبل الدفع؟',
        options: {
          'A': 'لأنه لا يهم طالما المنتج رخيص',
          'B': 'لتجنب شراء منتج فاسد وإهدار نقودي وصحتي',
          'C': 'فقط للحلويات وليس لباقي المنتجات',
        },
        correctKey: 'B',
        tip: 'المتسوق الذكي يضمن جودة وسلامة ما يدفع فيه أمواله.',
      ),
    ],
  ),

  // gm2: answer_key = ["A", "C", "B", "A", "C"]
  _MiniGameSpec(
    id: 'gm2',
    title: 'تحدي الميزانية (Budget Challenge)',
    icon: '📊',
    baseXp: 70,
    color: AppTheme.emerald,
    desc: 'قسّم مصروفك الأسبوعي بذكاء بين الاحتياجات والرغبات والادخار.',
    questions: [
      _QuizQuestion(
        question: 'ما هي القاعدة الذهبية الأشهر لتقسيم المصروف الأسبوعي؟',
        options: {
          'A': '50% احتياجات، 30% رغبات، 20% ادخار',
          'B': '90% ألعاب وحلويات و10% فقط للضروريات',
          'C': 'صرف 100% من المصروف في أول يوم',
        },
        correctKey: 'A',
        tip: 'قاعدة 50/30/20 تضمن لك المتعة والالتزام والادخار معاً!',
      ),
      _QuizQuestion(
        question: 'مصروفك الأسبوعي 100 ج.م، كم يجب أن تحوّش منه حسب نسبة 20% للادخار؟',
        options: {
          'A': '5 ج.م فقط',
          'B': '50 ج.م',
          'C': '20 ج.م',
        },
        correctKey: 'C',
        tip: '20% من 100 ج.م تساوي 20 ج.م تذهب مباشرة لحصالة أحلامك!',
      ),
      _QuizQuestion(
        question: 'متى هو أفضل وقت لوضع مبلغ الادخار في حصالتك؟',
        options: {
          'A': 'في نهاية الشهر إذا تبقى شيء بالصدفة',
          'B': 'فور استلام المصروف قبل البدء في الصرف',
          'C': 'فقط في الأعياد والمناسبات',
        },
        correctKey: 'B',
        tip: 'ادفع لنفسك وحصالتك أولاً! هكذا تضمن تحقيق أهدافك دائماً.',
      ),
      _QuizQuestion(
        question: 'إذا خصصت 30 ج.م للرغبات هذا الأسبوع وصرفتها كلها يوم الإثنين:',
        options: {
          'A': 'أتوقف عن شراء رغبات إضافية حتى الأسبوع القادم',
          'B': 'آخذ من فلوس الادخار وأكسر خطتي',
          'C': 'أصرف مصروف الطعام على الألعاب',
        },
        correctKey: 'A',
        tip: 'احترام حدود الميزانية يبني الانضباط المالي والثقة بالنفس.',
      ),
      _QuizQuestion(
        question: 'ما الفائدة الأكبر من تسجيل مصاريفك الأسبوعية في ورقة أو تطبيق FinFamily؟',
        options: {
          'A': 'تضيع الوقت بدون فائدة',
          'B': 'تجعلك تصرف أكثر',
          'C': 'تساعدك تعرف أين تذهب أموالك وتتحكم فيها بذكاء',
        },
        correctKey: 'C',
        tip: 'متابعة المصاريف تكشف لك العادات الصغيرة التي تستهلك مصروفك.',
      ),
    ],
  ),

  // gm3: answer_key = ["C", "A", "B", "B", "A"]
  _MiniGameSpec(
    id: 'gm3',
    title: 'احتياج ولا رغبة؟ (Needs vs Wants)',
    icon: '⚖️',
    baseXp: 50,
    color: AppTheme.gold,
    desc: 'صنّف العناصر بسرعة: هل هي ضرورية للعيش أم كمالية للترفيه؟',
    questions: [
      _QuizQuestion(
        question: 'أيٌّ من التالي يُعد "احتياجاً أساسياً" لا يمكن الاستغناء عنه؟',
        options: {
          'A': 'شحن جواهر في لعبة إلكترونية',
          'B': 'حذاء رياضي بإصدار محدود للزينة',
          'C': 'وجبة طعام صحية ومياه شرب نظيفة',
        },
        correctKey: 'C',
        tip: 'الطعام الصحي والمياه من أهم الاحتياجات الأساسية للحياة.',
      ),
      _QuizQuestion(
        question: 'شراء شوكولاتة إضافية بعد الغداء لمجرد التسلي يعتبر:',
        options: {
          'A': 'رغبة كمالية يمكن تأجيلها أو تنظيمها',
          'B': 'احتياج طبي طارئ',
          'C': 'فاتورة منزلية إلزامية',
        },
        correctKey: 'A',
        tip: 'الرغبات ممتعة، لكنها تأتي بعد تلبية الاحتياجات والادخار.',
      ),
      _QuizQuestion(
        question: 'الدواء عند المرض ودفاتر المدرسة الأساسية تُصنف ضمن:',
        options: {
          'A': 'الرفاهيات غير المهمة',
          'B': 'الاحتياجات الضرورية',
          'C': 'الهدايا الترفيهية',
        },
        correctKey: 'B',
        tip: 'الصحة والتعليم أساس نجاحك ومستقبلك!',
      ),
      _QuizQuestion(
        question: 'لديك حقيبة مدرسية سليمة تماماً، لكنك رأيت حقيبة جديدة عليها شخصية كرتونية تحبها:',
        options: {
          'A': 'احتياج عاجل يجب شراؤه فوراً',
          'B': 'رغبة يمكن وضعها كهدف ادخار لاحقاً',
          'C': 'ضرورة قصوى لا تنتظر',
        },
        correctKey: 'B',
        tip: 'عندما تملك بديلاً سليماً، يصبح شراء الجديد "رغبة" لا "احتياجاً"!',
      ),
      _QuizQuestion(
        question: 'عندما يكون معك مبلغ محدود، بماذا تبدأ أولاً؟',
        options: {
          'A': 'الاحتياجات الضرورية ثم الادخار ثم الرغبات',
          'B': 'الرغبات أولاً وبعدها نرى ما يتبقى',
          'C': 'الألعاب الإلكترونية قبل الأدوات المدرسية',
        },
        correctKey: 'A',
        tip: 'ترتيب الأولويات هو سر الذكاء المالي!',
      ),
    ],
  ),

  // gm4: answer_key = ["B", "A", "C", "B"] (4 questions!)
  _MiniGameSpec(
    id: 'gm4',
    title: 'تخمين الأسعار (Guess Price)',
    icon: '🏷️',
    baseXp: 40,
    color: AppTheme.coral,
    desc: 'خمّن السعر الأقرب للمشتريات اليومية لتصبح متسوقاً واعياً.',
    questions: [
      _QuizQuestion(
        question: 'ما السعر التقريبي المنطقي لعلبة ألوان خشبية مدرسية جيدة في مصر؟',
        options: {
          'A': '2 ج.م فقط',
          'B': 'حوالي 35 إلى 60 ج.م',
          'C': '900 ج.م',
        },
        correctKey: 'B',
        tip: 'معرفة نطاق الأسعار الحقيقية تحميك من دفع سعر مبالغ فيه!',
      ),
      _QuizQuestion(
        question: 'ما السعر المنطقي لزجاجة مياه معدنية صغيرة (600 مل) من السوبرماركت؟',
        options: {
          'A': 'حوالي 6 إلى 10 ج.م',
          'B': '120 ج.م',
          'C': '250 ج.م',
        },
        correctKey: 'A',
        tip: 'الوعي بأسعار السلع اليومية يساعدك تحسب مصروفك بدقة.',
      ),
      _QuizQuestion(
        question: 'إذا كان سعر كراسة مدرسية واحدة 12 ج.م، فكم تقريباً سعر 5 كراسات؟',
        options: {
          'A': '25 ج.م',
          'B': '120 ج.م',
          'C': '60 ج.م',
        },
        correctKey: 'C',
        tip: '12 × 5 = 60 ج.م! الحساب السريع قبل الكاشير يحمي ميزانيتك.',
      ),
      _QuizQuestion(
        question: 'لماذا قد يكون سعر نفس اللعبة في متجر إلكتروني مختلفاً عن متجر آخر؟',
        options: {
          'A': 'لأن الأرقام تُكتب عشوائياً',
          'B': 'بسبب تكاليف الشحن والعروض والخصومات',
          'C': 'الأسعار لا تختلف أبداً بين المتاجر',
        },
        correctKey: 'B',
        tip: 'دائماً احسب السعر النهائي شاملاً الشحن قبل اتخاذ قرار الشراء!',
      ),
    ],
  ),

  // gm5: answer_key = ["D", "B", "A", "C", "B"] (4 options A/B/C/D!)
  _MiniGameSpec(
    id: 'gm5',
    title: 'صياد العملات (Coin Catcher)',
    icon: '🪙',
    baseXp: 55,
    color: AppTheme.gold,
    desc: 'اجمع العملات النقدية وتجنب فخاخ الصرف غير المبرر.',
    questions: [
      _QuizQuestion(
        question: 'حصلت على عيدية 200 ج.م، ما هو التصرف الأذكى للحفاظ على عملاتك؟',
        options: {
          'A': 'شراء كل الحلوى في المحل مرة واحدة',
          'B': 'تركها مبعثرة في الغرفة بدون عدّها',
          'C': 'إضاعتها في ألعاب حظ غير مضمونة',
          'D': 'وضع جزء منها في حصالة هدفك والاستمتاع بجزء بسيط',
        },
        correctKey: 'D',
        tip: 'تقسيم العيدية بين الادخار والمتعة يصنع ثروة صغيرة بسرعة!',
      ),
      _QuizQuestion(
        question: 'إذا وفّرت 5 ج.م يومياً من الفكة، كم ستجمع خلال 10 أيام؟',
        options: {
          'A': '15 ج.م',
          'B': '50 ج.م',
          'C': '25 ج.م',
          'D': '100 ج.م',
        },
        correctKey: 'B',
        tip: '5 × 10 = 50 ج.م! العملات الصغيرة تتراكم وتصنع فرقاً كبيراً.',
      ),
      _QuizQuestion(
        question: 'أيٌّ من هذه العادات يعتبر "فخ صرف" يستهلك فلوسك بسرعة دون أن تشعر؟',
        options: {
          'A': 'شراء سناك ومشروبات غازية كل يوم بدون تخطيط',
          'B': 'إحضار زجاجة ماء وساندوتش صحي من المنزل',
          'C': 'وضع الفكة في حصالة الأهداف',
          'D': 'إنجاز المهام المنزلية لكسب مكافأة',
        },
        correctKey: 'A',
        tip: 'المصاريف اليومية الصغيرة المتكررة تسمى "تسرب المصروف"!',
      ),
      _QuizQuestion(
        question: 'معك 3 ورقات فئة 20 ج.م وورقتان فئة 10 ج.م، كم إجمالي ما معك؟',
        options: {
          'A': '50 ج.م',
          'B': '60 ج.م',
          'C': '80 ج.م',
          'D': '100 ج.م',
        },
        correctKey: 'C',
        tip: '(3 × 20) + (2 × 10) = 60 + 20 = 80 ج.م. ممتاز في عدّ النقود!',
      ),
      _QuizQuestion(
        question: 'ماذا تفعل إذا وجدت خصماً وهمياً على منتج لست بحاجة إليه أصلاً؟',
        options: {
          'A': 'أشتريه فوراً قبل انتهاء العرض',
          'B': 'أوفر نقودي لأنني لست بحاجة للمنتج',
          'C': 'أشتري قطعتين لأحصل على خصم أكبر',
          'D': 'أستلف من صديقي لشرائه',
        },
        correctKey: 'B',
        tip: 'توفير 100% من سعر شيء لا تحتاجه هو أفضل عرض على الإطلاق!',
      ),
    ],
  ),

  // gm6: answer_key = ["A", "B", "C", "A", "B"]
  _MiniGameSpec(
    id: 'gm6',
    title: 'تصنيف المصاريف (Expense Sorting)',
    icon: '📑',
    baseXp: 45,
    color: AppTheme.blue,
    desc: 'صنّف النفقات بحسب أولويتها في الحياة اليومية.',
    questions: [
      _QuizQuestion(
        question: 'دفع فاتورة الكهرباء والمياه للمنزل يُصنف كـ:',
        options: {
          'A': 'مصروف أساسي شهري ملزم',
          'B': 'مصروف ترفيهي اختياري',
          'C': 'هدية أعياد ميلاد',
        },
        correctKey: 'A',
        tip: 'الفواتير الأساسية مثل الكهرباء والمياه لها الأولوية القصوى في ميزانية العائلة.',
      ),
      _QuizQuestion(
        question: 'تذكرة سينما ومقرمشات في نهاية الأسبوع تُصنف ضمن فئة:',
        options: {
          'A': 'الصحة والعلاج',
          'B': 'الترفيه والفسح',
          'C': 'الأدوات المدرسية',
        },
        correctKey: 'B',
        tip: 'تصنيف المصاريف يساعدك ترى كم تنفق على الترفيه مقارنة بالادخار.',
      ),
      _QuizQuestion(
        question: 'تحويل 30 ج.م من كارت ميزة إلى "حصالة الدراجة" يُعتبر:',
        options: {
          'A': 'إنفاقاً على المطاعم',
          'B': 'خسارة مالية',
          'C': 'ادخاراً واستثماراً في هدفك',
        },
        correctKey: 'C',
        tip: 'التحويل لحصالتك ليس صرفاً — إنه بناء لأحلامك!',
      ),
      _QuizQuestion(
        question: 'شراء كتب قصصية مفيدة أو دورة برمجة للأطفال يُصنف ضمن:',
        options: {
          'A': 'التعليم وتطوير المهارات',
          'B': 'الوجبات السريعة',
          'C': 'الإهدار غير المفيد',
        },
        correctKey: 'A',
        tip: 'الاستثمار في عقلك وتعلمك هو أغلى استثمار في حياتك!',
      ),
      _QuizQuestion(
        question: 'مصاريف غير متوقعة مثل إصلاح إطار الدراجة المثقوب تُسمى:',
        options: {
          'A': 'مصاريف ترفيهية',
          'B': 'مصاريف طوارئ يجب الاحتياط لها',
          'C': 'مكافآت يومية',
        },
        correctKey: 'B',
        tip: 'وجود مبلغ احتياطي للطوارئ يحميك من المفاجآت!',
      ),
    ],
  ),

  // gm7: answer_key = ["C", "B", "A", "B", "C"]
  _MiniGameSpec(
    id: 'gm7',
    title: 'حساب الباقي (Change Maker)',
    icon: '🧮',
    baseXp: 65,
    color: AppTheme.purple,
    desc: 'احسب الباقي المستحق بدقة لتتأكد من استلام فلوسك كاملة.',
    questions: [
      _QuizQuestion(
        question: 'اشتريت أدوات رسم بمبلغ 65 ج.م ودفعت للبائع ورقة 100 ج.م. كم الباقي؟',
        options: {
          'A': '25 ج.م',
          'B': '45 ج.م',
          'C': '35 ج.م',
        },
        correctKey: 'C',
        tip: '100 - 65 = 35 ج.م! عدّ الباقي دائماً قبل مغادرة الكاشير.',
      ),
      _QuizQuestion(
        question: 'ثمن كتاب 42 ج.م وثمن قلم 8 ج.م، ودفعت 100 ج.م. كم يرجع لك؟',
        options: {
          'A': '40 ج.م',
          'B': '50 ج.م',
          'C': '60 ج.م',
        },
        correctKey: 'B',
        tip: '42 + 8 = 50 ج.م، والباقي 100 - 50 = 50 ج.م!',
      ),
      _QuizQuestion(
        question: 'دفعت 50 ج.م لشراء عصير بـ 17 ج.م وساندوتش بـ 23 ج.م. كم الباقي؟',
        options: {
          'A': '10 ج.م',
          'B': '20 ج.م',
          'C': '15 ج.م',
        },
        correctKey: 'A',
        tip: '17 + 23 = 40 ج.م، والباقي 50 - 40 = 10 ج.م!',
      ),
      _QuizQuestion(
        question: 'رصيد كارت ميزة 150 ج.م، واشتريت كرة قدم بـ 85 ج.م. كم يتبقى في كارتك؟',
        options: {
          'A': '75 ج.م',
          'B': '65 ج.م',
          'C': '55 ج.م',
        },
        correctKey: 'B',
        tip: '150 - 85 = 65 ج.م! متابعة رصيد كارتك تمنع المفاجآت.',
      ),
      _QuizQuestion(
        question: 'أخطأ البائع وأعطاك 10 ج.م زيادة عن الباقي الصحيح. ما التصرف الأمين؟',
        options: {
          'A': 'آخذها بسرعة ولا أتكلم',
          'B': 'أشتري بها حلوى فوراً',
          'C': 'أعيد له الـ 10 ج.م بأمانة واحترام',
        },
        correctKey: 'C',
        tip: 'الأمانة والنزاهة هما أهم صفات البطل المالي الحقيقي!',
      ),
    ],
  ),

  // gm8: answer_key = ["B", "A", "B", "C", "A"]
  _MiniGameSpec(
    id: 'gm8',
    title: 'المتسوق الذكي (Smart Shopper)',
    icon: '🛍️',
    baseXp: 50,
    color: AppTheme.emerald,
    desc: 'قارن بين العروض واشترِ السلعة ذات القيمة الحقيقية.',
    questions: [
      _QuizQuestion(
        question: 'عرض "اشترِ 2 بسعر 1" لمنتج لا تحتاجه وستنتهي صلاحيته غداً:',
        options: {
          'A': 'أشتريه فوراً لأن عليه خصماً كبيراً',
          'B': 'أتجنبه لأنه إهدار للمال دون فائدة حقيقية',
          'C': 'أشتري 4 قطع منه',
        },
        correctKey: 'B',
        tip: 'الخصم الحقيقي يكون فقط على شيء تحتاجه فعلاً وبجودة ممتازة.',
      ),
      _QuizQuestion(
        question: 'شاهدت إعلاناً مبهراً للعبة غالية جداً وشعرت برغبة مفاجئة في شرائها. ما هي "قاعدة الـ 24 ساعة"؟',
        options: {
          'A': 'أنتظر يوماً كاملاً وأفكر هل أحتاجها فعلاً قبل الشراء',
          'B': 'أشتريها خلال 24 ثانية',
          'C': 'أطلبها مرتين للتأكد',
        },
        correctKey: 'A',
        tip: 'الانتظار 24 ساعة يمنع الندم ويجعلك تتأكد من قرارك المالي!',
      ),
      _QuizQuestion(
        question: 'علبة عصير 1 لتر بـ 30 ج.م، وزجاجة صغيرة 250 مل بـ 12 ج.م. أيهما أوفر لكل لتر للعائلة؟',
        options: {
          'A': 'شراء 4 زجاجات صغيرة (48 ج.م)',
          'B': 'العبوة العائلية 1 لتر (30 ج.م) لأنها توفر 18 ج.م',
          'C': 'نفس السعر تماماً',
        },
        correctKey: 'B',
        tip: 'حساب سعر الوحدة (اللتر أو الكيلو) يكشف لك الصفقة الأوفر فعلاً!',
      ),
      _QuizQuestion(
        question: 'قبل شراء منتج إلكتروني أو لعبة أونلاين، ما الذي يجب التأكد منه مع ولي الأمر؟',
        options: {
          'A': 'لون الإعلان فقط',
          'B': 'أن أسرع في الدفع بدون قراءة',
          'C': 'تقييمات المشترين وسياسة الاسترجاع وموافقة ولي الأمر',
        },
        correctKey: 'C',
        tip: 'مراجعة التقييمات ومشاورة بابا أو ماما تحميك من المنتجات الرديئة.',
      ),
      _QuizQuestion(
        question: 'أيٌّ من الحذاءين صفقة أذكى على المدى الطويل؟',
        options: {
          'A': 'حذاء متين بـ 300 ج.م يدوم عاماً كاملاً',
          'B': 'حذاء رديء بـ 200 ج.م يتمزق بعد أسبوعين فتشتري غيره',
          'C': 'الأغلى دائماً حتى لو كان غير مريح',
        },
        correctKey: 'A',
        tip: 'القيمة الحقيقية تعني توازن الجودة مع السعر، وليس الأرخص فقط!',
      ),
    ],
  ),

  // gm9: answer_key = ["A", "C", "B", "A", "D"] (4 options A/B/C/D!)
  _MiniGameSpec(
    id: 'gm9',
    title: 'محقق الاحتيال (Scam Detective)',
    icon: '🕵️',
    baseXp: 50,
    color: AppTheme.coral,
    desc: 'اكتشف الرسائل والمواقع المزيفة واحمِ رقم PIN لكارتك.',
    questions: [
      _QuizQuestion(
        question: 'وصلتك رسالة: "مبروك ربحت 100,000 ج.م! أرسل رقم كارت ميزة والـ PIN لاستلام الجائزة":',
        options: {
          'A': 'أحذفها فوراً وأبلغ بابا أو ماما — هذه محاولة احتيال!',
          'B': 'أرسل رقم الـ PIN سريعاً حتى لا تضيع الجائزة',
          'C': 'أرسل صورة وجهي وكود العائلة',
          'D': 'أشارك الرابط مع أصدقائي في المدرسة',
        },
        correctKey: 'A',
        tip: 'لا توجد جوائز تطلب رقمك السري! أي طلب للـ PIN هو احتيال مؤكد.',
      ),
      _QuizQuestion(
        question: 'ما هي البيانات السرية التي يجب ألا تشاركها أبداً مع أي غريب على الإنترنت؟',
        options: {
          'A': 'لونك المفضل فقط',
          'B': 'اسم مادتك الدراسية المفضلة',
          'C': 'رقم الـ PIN، كود الـ CVV، ورموز التحقق OTP',
          'D': 'اسم فريقك الرياضي المفضل',
        },
        correctKey: 'C',
        tip: 'الـ PIN و CVV و OTP مفاتيح خزنتك الرقمية — احتفظ بها سرية تماماً!',
      ),
      _QuizQuestion(
        question: 'شخص في لعبة أونلاين وعدك بشحن جواهر مجانية لو أعطيته كلمة سر حسابك:',
        options: {
          'A': 'أعطيه كلمة السر لمدة 5 دقائق فقط',
          'B': 'أرفض وأحظره فوراً لأنها خدعة لسرقة الحساب',
          'C': 'أعطيه كارت ميزة الخاص بي بدلاً منها',
          'D': 'أضغط على الرابط المشبوه الذي أرسله',
        },
        correctKey: 'B',
        tip: 'عروض "الشحن المجاني" مقابل كلمة السر أشهر حيلة لسرقة حسابات الأطفال!',
      ),
      _QuizQuestion(
        question: 'كيف تتأكد أن الموقع الإلكتروني آمن قبل التصفح مع ولي الأمر؟',
        options: {
          'A': 'يبدأ بـ https:// وبجانبه علامة القفل ومن مصدر رسمي موثوق',
          'B': 'يحتوي على إعلانات كثيرة تومض بألوان ساطعة',
          'C': 'يطلب منك الإسراع خلال 10 ثوانٍ وإلا سيُغلق حسابك',
          'D': 'يرسل لك ملفات غريبة لتحميلها فوراً',
        },
        correctKey: 'A',
        tip: 'المحتالون يستعجلونك دائماً حتى لا تفكر — تمهّل واستشر ولي أمرك!',
      ),
      _QuizQuestion(
        question: 'ماذا تفعل فوراً إذا شككت أنك ضغطت على رابط مشبوه أو فقدت كارتك؟',
        options: {
          'A': 'أخفي الأمر عن الجميع',
          'B': 'أنتظر أسبوعاً لأرى ماذا سيحدث',
          'C': 'أكتب رقمي السري في التعليقات',
          'D': 'أخبر بابا أو ماما فوراً لتجميد الكارت وتأمين الحساب',
        },
        correctKey: 'D',
        tip: 'التصرف السريع وإخبار ولي الأمر يحمي أموالك في ثوانٍ!',
      ),
    ],
  ),

  // gm10: answer_key = ["C", "A", "B", "B", "C"]
  _MiniGameSpec(
    id: 'gm10',
    title: 'المستثمر المستقبلي (Future Investor)',
    icon: '📈',
    baseXp: 60,
    color: AppTheme.navy,
    desc: 'افهم سحر نمو الأموال بالصبر والاستثمار الذكي طويل الأمد.',
    questions: [
      _QuizQuestion(
        question: 'ماذا يعني "العائد الاستثماري" على أموالك المدخرة؟',
        options: {
          'A': 'رسوم تُخصم من رصيدك كل يوم',
          'B': 'خسارة جزء من مدخراتك',
          'C': 'أرباح إضافية تنمو بها أموالك مع الوقت والصبر',
        },
        correctKey: 'C',
        tip: 'في الاستثمار، أموالك تعمل لأجلك وتنمو تدريجياً بمرور الوقت!',
      ),
      _QuizQuestion(
        question: 'لماذا يقول خبراء المال: "لا تضع كل البيض في سلة واحدة"؟',
        options: {
          'A': 'لأن التنويع يقلل المخاطر ويحمي مدخراتك',
          'B': 'لأن البيض ثقيل جداً',
          'C': 'لأن الاستثمار لا يحتاج لأي تخطيط',
        },
        correctKey: 'A',
        tip: 'التنويع يعني توزيع أموالك بحكمة حتى لا تتأثر لو تعثر مشروع واحد.',
      ),
      _QuizQuestion(
        question: 'ما هو العامل السحري الذي يجعل المدخرات الصغيرة تكبر كثيراً عبر السنوات؟',
        options: {
          'A': 'إنفاق الأرباح كل يوم',
          'B': 'الاستمرار والوقت والنمو التراكمي (الربح على الربح)',
          'C': 'المغامرة بكل المال في يوم واحد',
        },
        correctKey: 'B',
        tip: 'النمو التراكمي مثل كرة الثلج الصغيرة التي تكبر كلما استمرت في التدحرج!',
      ),
      _QuizQuestion(
        question: 'أيٌّ من الأفكار التالية يمثل مشروعاً صغيراً تعليمياً ذكياً بإشراف الأهل؟',
        options: {
          'A': 'إنفاق المصروف على المراهنات والألعاب العشوائية',
          'B': 'صنع أساور أو رسومات يدوية وبيعها للأقارب وتوفير الأرباح',
          'C': 'الاقتراض من الأصدقاء بدون خطة سداد',
        },
        correctKey: 'B',
        tip: 'ريادة الأعمال تبدأ بتقديم قيمة حقيقية ومفيدة للآخرين!',
      ),
      _QuizQuestion(
        question: 'ما القاعدة الأهم قبل اتخاذ أي قرار مالي كبير أو استثماري؟',
        options: {
          'A': 'تصديق أي إعلان يعد بثراء سريع خلال ساعة',
          'B': 'أخذ القرار سراً بدون استشارة أحد',
          'C': 'التعلم الجيد ومشاورة ولي الأمر وتجنب وعود الثراء السريع',
        },
        correctKey: 'C',
        tip: 'الاستثمار الحقيقي يحتاج علماً وصبراً، ولا يوجد ثراء سريع آمن!',
      ),
    ],
  ),

  // gm11: answer_key = ["D", "A", "C", "B", "A"] (4 options A/B/C/D!)
  _MiniGameSpec(
    id: 'gm11',
    title: 'بطل الادخار (Saving Hero)',
    icon: '🐷',
    baseXp: 50,
    color: AppTheme.emerald,
    desc: 'تحدَّ نفسك وادّخر لشراء حلمك بخطوات ثابتة دون استعجال.',
    questions: [
      _QuizQuestion(
        question: 'تريد شراء دراجة ثمنها 1200 ج.م، وتستطيع ادخار 100 ج.م شهرياً. ما هي خطة البطل؟',
        options: {
          'A': 'الاستسلام لأن المبلغ يبدو كبيراً',
          'B': 'صرف الـ 100 ج.م كل شهر على أشياء صغيرة',
          'C': 'التخلي عن الحلم تماماً',
          'D': 'الالتزام بالادخار 12 شهراً وإنجاز مهام إضافية لتقليص المدة',
        },
        correctKey: 'D',
        tip: 'تقسيم الهدف الكبير لخطوات شهرية + مهام إضافية يجعلك تصل أسرع!',
      ),
      _QuizQuestion(
        question: 'ما أفضل طريقة لتحفيز نفسك على مواصلة الادخار لهدفك؟',
        options: {
          'A': 'وضع اسم وصورة لهدفك في حصالة FinFamily ومتابعة نسبة التقدم',
          'B': 'نسيان المبلغ المستهدف تماماً',
          'C': 'سحب المال من الحصالة كل يومين',
          'D': 'عدم تحديد هدف واضح للادخار',
        },
        correctKey: 'A',
        tip: 'رؤية شريط التقدم يقترب من 100% تعطيك طاقة حماس رائعة!',
      ),
      _QuizQuestion(
        question: 'وفّرت 250 ج.م لهدف ثمنه 400 ج.م، كم يتبقى لك لتحقيقه بالكامل؟',
        options: {
          'A': '200 ج.م',
          'B': '100 ج.م',
          'C': '150 ج.م',
          'D': '250 ج.م',
        },
        correctKey: 'C',
        tip: '400 - 250 = 150 ج.م! أكثر من نصف الطريق تم بنجاح!',
      ),
      _QuizQuestion(
        question: 'عندما تحصل على مكافأة إضافية 50 ج.م من مهمة منزلية وأنت قريب من هدفك:',
        options: {
          'A': 'أصرفها كلها في نفس اللحظة',
          'B': 'أضيفها أو أضيف أغلبها إلى حصالة هدفي لأصل أسرع',
          'C': 'أتوقف عن الادخار بقية الشهر',
          'D': 'أحذف الهدف من التطبيق',
        },
        correctKey: 'B',
        tip: 'توجيه المكافآت الإضافية لحصالتك يختصر وقت الوصول لهدفك للنصف!',
      ),
      _QuizQuestion(
        question: 'عندما تصل إلى 100% من هدفك وتشتري ما حلمت به من مدخراتك، ماذا تتعلم؟',
        options: {
          'A': 'قيمة الصبر والتخطيط، وأنني أستطيع تحقيق أحلام أكبر مستقبلاً',
          'B': 'أن الادخار غير مفيد',
          'C': 'أن أتوقف عن وضع أهداف جديدة',
          'D': 'ألا أحسب مصروفي مجدداً',
        },
        correctKey: 'A',
        tip: 'فرحة شراء حلمك من تعبك وتخطيطك شعور لا يُقدر بثمن! 🏆',
      ),
    ],
  ),
];

class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key, this.refreshSignal});

  /// Bumped by ChildNavShell when this tab is reopened, so the IndexedStack tab refetches.
  final ValueNotifier<int>? refreshSignal;

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  // Lessons whose completion POST is still in flight (blocks double claims)
  final Set<String> _claimingLessonIds = {};
  final Set<String> _completedGamesToday = {};
  bool _isLoading = true;
  String? _loadError;

  final List<Map<String, dynamic>> _lessons = [
    {
      'id': 'les_1',
      'title': 'أساسيات المال والنقود',
      'icon': '🪙',
      'xp': 100,
      'status': 'in_progress',
      'desc': 'ما هو المال ولماذا نستخدمه في حياتنا اليومية؟',
      'content':
          'النقود هي وسيلة للتبادل بدلاً من المقايضة القديمة. نستخدمها لشراء ما نحتاجه ولتحديد قيمة الأشياء، كما نستخدمها للادخار للمستقبل.',
    },
    {
      'id': 'les_2',
      'title': 'الاحتياجات مقابل الرغبات',
      'icon': '⚖️',
      'xp': 120,
      'status': 'locked',
      'desc': 'كيف تفرق بين ما تحتاجه للعيش وما تريده للتسلية.',
      'content':
          'الاحتياجات هي الضروريات التي لا غنى عنها مثل الطعام، الشراب، المسكن، والعلاج. أما الرغبات فهي الأشياء الكمالية مثل الألعاب والحلوى الزائدة.',
    },
    {
      'id': 'les_3',
      'title': 'كيف تضع ميزانية لنفسك',
      'icon': '📊',
      'xp': 150,
      'status': 'locked',
      'desc': 'طريقة تقسيم مصروفك الأسبوعي بذكاء.',
      'content':
          'الميزانية هي خطتك المالية. قسّم مصروفك لقاعدة 50/30/20: 50% لاحتياجاتك، 30% لرغباتك، و20% ادخرها دائماً في حصالتك الذكية.',
    },
    {
      'id': 'les_4',
      'title': 'سحر الادخار والاستثمار',
      'icon': '🐷',
      'xp': 150,
      'status': 'locked',
      'desc': 'كيف تجعل الجنيهات القليلة تبني أحلامك الكبيرة.',
      'content':
          'الادخار المنتظم هو بوابتك لتحقيق أهدافك الكبيرة لشراء ما تحلم به في المستقبل دون استدانة أو إحراج.',
    },
    {
      'id': 'les_5',
      'title': 'المدفوعات الرقمية وكارت ميزة',
      'icon': '💳',
      'xp': 140,
      'status': 'locked',
      'desc': 'كيف يعمل كارتك البنكي والدفع بدون تلامس.',
      'content':
          'كارت ميزة يتيح لك الدفع الإلكتروني الآمن في المحلات وعبر الإنترنت بدون حمل نقود ورقية قد تضيع منك.',
    },
    {
      'id': 'les_6',
      'title': 'الأمان ومكافحة الاحتيال أونلاين',
      'icon': '🛡️',
      'xp': 160,
      'status': 'locked',
      'desc': 'حافظ على رقم الـ PIN السري ولا تشاركه مع أحد.',
      'content':
          'رقمك السري PIN وكود الـ CVV خلف الكارت سريان تماماً! لا تخبر بهما أي شخص أو تشاركهما على الرسائل إطلاقاً.',
    },
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    widget.refreshSignal?.addListener(_handleRefresh);
    _loadLessonProgress();
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_handleRefresh);
    _tabController.dispose();
    super.dispose();
  }

  void _handleRefresh() {
    _loadLessonProgress();
  }

  AuthState? _tryReadAuth() {
    try {
      return Provider.of<AuthState>(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  /// Real child id for the per-child progress cache. Never falls back to a shared key:
  /// if /auth/me has not loaded yet, try once more, otherwise skip local caching.
  Future<String?> _resolveChildId(AuthState? auth) async {
    if (auth == null) return null;
    var id = auth.user?['id']?.toString();
    if (id == null || id.isEmpty) {
      await auth.refreshCurrentUser();
      id = auth.user?['id']?.toString();
    }
    return (id == null || id.isEmpty) ? null : id;
  }

  Future<void> _loadLessonProgress() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    try {
      final auth = _tryReadAuth();
      final prefs = await SharedPreferences.getInstance();
      // Purge the legacy shared cache that leaked progress between children
      await prefs.remove('completed_lessons_default');
      final childId = await _resolveChildId(auth);
      final cacheKey = childId == null ? null : 'completed_lessons_$childId';
      List<String> completed = (cacheKey == null ? null : prefs.getStringList(cacheKey)) ?? <String>[];
      String? fetchError;

      // Server list is authoritative: replace the local cache with it (no merge)
      try {
        final res = await ApiClient().get(ApiConfig.lessonsCompleted);
        if (res.data is List) {
          completed = (res.data as List).map((e) => e.toString()).toList();
          if (cacheKey != null) {
            await prefs.setStringList(cacheKey, completed);
          }
        }
      } catch (e) {
        fetchError = ApiErrorHandler.getErrorMessage(e);
      }

      if (!mounted) return;
      setState(() {
        final statuses = computeLessonStatuses(
          _lessons.map((l) => l['id'] as String).toList(),
          completed,
        );
        for (int i = 0; i < _lessons.length; i++) {
          _lessons[i]['status'] = statuses[i];
        }
        _loadError = fetchError;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = ApiErrorHandler.getErrorMessage(e);
        _isLoading = false;
      });
    }
  }

  Future<void> _completeLesson(Map<String, dynamic> lesson) async {
    final id = lesson['id'] as String;
    // In-flight guard: a reopened sheet / second tap must not claim the same lesson twice
    if (_claimingLessonIds.contains(id)) return;
    setState(() => _claimingLessonIds.add(id));

    try {
      final auth = _tryReadAuth();
      final int clientXp = (lesson['xp'] as num?)?.toInt() ?? 20;
      int awardedXp = clientXp;
      bool alreadyCompleted = false;

      // Send authoritative lesson completion to backend (FF-17: fail-closed on backend rejection)
      try {
        final res = await ApiClient().post(
          ApiConfig.lessonsComplete,
          data: {'lesson_id': id, 'xp': clientXp},
        );
        if (res.data != null && res.data is Map) {
          alreadyCompleted = res.data['already_completed'] == true;
          final int? newXp = (res.data['current_xp'] as num?)?.toInt();
          final int? newLevel = (res.data['current_level'] as num?)?.toInt();
          final int? serverAwarded = (res.data['xp_awarded'] as num?)?.toInt();
          if (serverAwarded != null) {
            awardedXp = serverAwarded;
          }
          if (newXp != null && !alreadyCompleted) {
            auth?.updateChildStats(xp: newXp, level: newLevel);
          }
        }
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ApiErrorHandler.getErrorMessage(e)),
            backgroundColor: AppTheme.coral,
          ),
        );
        return;
      }

      // The server now has this lesson as completed (newly or already)
      final childId = await _resolveChildId(auth);
      if (childId != null) {
        final prefs = await SharedPreferences.getInstance();
        final cacheKey = 'completed_lessons_$childId';
        final completed = prefs.getStringList(cacheKey) ?? <String>[];
        if (!completed.contains(id)) {
          completed.add(id);
          await prefs.setStringList(cacheKey, completed);
        }
      }

      await Future.wait([
        _loadLessonProgress(),
        if (auth != null) auth.refreshCurrentUser(),
      ]);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        alreadyCompleted
            ? SnackBar(
                content: Text('لقد أتممت درس "${lesson['title']}" مسبقاً'),
                backgroundColor: AppTheme.navy,
              )
            : SnackBar(
                content: Text('مبروك! أتممت درس "${lesson['title']}" وحصلت على +$awardedXp XP! 🎓'),
                backgroundColor: AppTheme.emerald,
              ),
      );
    } finally {
      if (mounted) setState(() => _claimingLessonIds.remove(id));
    }
  }

  void _openLesson(Map<String, dynamic> lesson) {
    final isLocked = lesson['status'] == 'locked';
    if (isLocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الدرس مغلق حالياً 🔒. أنجز الدروس السابقة أولاً لفتحه!'),
          backgroundColor: AppTheme.coral,
        ),
      );
      return;
    }
    if (_claimingLessonIds.contains(lesson['id'])) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('جاري تسجيل الدرس... ⏳')),
      );
      return;
    }

    final isDone = lesson['status'] == 'completed';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Text(
                  (lesson['icon'] ?? '📖').toString(),
                  style: const TextStyle(fontSize: 48),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                (lesson['title'] ?? 'درس مالي').toString(),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.titleColor(context),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                (lesson['desc'] ?? '').toString(),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppTheme.subtitleColor(context)),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.scaffoldBg(context),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.borderColor(context)),
                ),
                child: Text(
                  (lesson['content'] ?? lesson['desc'] ?? '').toString(),
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.65,
                    color: AppTheme.isDark(context)
                        ? AppTheme.textPrimaryDark
                        : AppTheme.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  if (!isDone && !_claimingLessonIds.contains(lesson['id'])) {
                    _completeLesson(lesson);
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: isDone ? Colors.grey.shade500 : AppTheme.emerald,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text(
                  isDone
                      ? 'تم إنهاء هذا الدرس مسبقاً'
                      : 'فهمت الدرس وأريد المكافأة 🎓 (+${lesson['xp']} XP)',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _playMiniGame(_MiniGameSpec game) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _MiniGameQuizSheet(
        game: game,
        onGameCompleted: (passed, stats) {
          if (!mounted) return;
          if (passed) {
            setState(() => _completedGamesToday.add(game.id));
          }
          final auth = _tryReadAuth();
          if (auth != null) {
            auth.updateChildStats(
              xp: stats['new_xp'] as int?,
              level: stats['new_level'] as int?,
              streak: stats['new_streak'] as int?,
              balance: stats['new_balance'] as double?,
            );
            auth.refreshCurrentUser();
          }
        },
      ),
    );
  }

  Widget _buildErrorBanner() {
    if (_loadError == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.coral.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.coral.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi_off_rounded, color: AppTheme.coral, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _loadError!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.coral,
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          TextButton(
            onPressed: _loadLessonProgress,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'إعادة المحاولة',
              style: TextStyle(
                color: AppTheme.coral,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = AppTheme.isDark(context);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        title: const Text('التعلم والألعاب المالية 🎮'),
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppTheme.titleColor(context),
          unselectedLabelColor: AppTheme.subtitleColor(context),
          indicatorColor: isDark ? AppTheme.emerald : AppTheme.navy,
          indicatorWeight: 3,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          tabs: const [
            Tab(icon: Icon(Icons.school_outlined), text: 'الدروس والمسار'),
            Tab(icon: Icon(Icons.sports_esports_outlined), text: 'الألعاب والتحديات'),
          ],
        ),
      ),
      body: SafeArea(
        child: TabBarView(
          controller: _tabController,
          children: [
            // Lessons Tab with RefreshIndicator, loading bar & retry banner
            RefreshIndicator(
              onRefresh: _loadLessonProgress,
              color: AppTheme.emerald,
              child: Column(
                children: [
                  if (_isLoading)
                    const LinearProgressIndicator(
                      minHeight: 3,
                      color: AppTheme.emerald,
                      backgroundColor: Colors.transparent,
                    ),
                  _buildErrorBanner(),
                  Expanded(
                    child: ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                      itemCount: _lessons.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final l = _lessons[index];
                        final isDone = l['status'] == 'completed';
                        final isLocked = l['status'] == 'locked';

                        return GestureDetector(
                          onTap: () => _openLesson(l),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppTheme.cardBg(context),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: isDone
                                    ? AppTheme.emerald.withValues(alpha: 0.5)
                                    : AppTheme.borderColor(context),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: isDark ? 0.14 : 0.02),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: isLocked
                                        ? (isDark
                                            ? Colors.white.withValues(alpha: 0.06)
                                            : Colors.grey.shade100)
                                        : AppTheme.navy.withValues(
                                            alpha: isDark ? 0.35 : 0.08,
                                          ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: Text(
                                      isLocked ? '🔒' : l['icon'].toString(),
                                      style: const TextStyle(fontSize: 22),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l['title'].toString(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: isLocked
                                              ? AppTheme.textMuted
                                              : AppTheme.titleColor(context),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        l['desc'].toString(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.subtitleColor(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (isDone)
                                  const Icon(Icons.check_circle, color: AppTheme.emerald, size: 22)
                                else if (_claimingLessonIds.contains(l['id']))
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppTheme.emerald,
                                    ),
                                  )
                                else if (!isLocked)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: AppTheme.gold.withValues(alpha: 0.22),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '+${l['xp']} XP',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? AppTheme.gold : AppTheme.navy,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),

            // Games Tab with RefreshIndicator, error banner & Perfect Day banner
            RefreshIndicator(
              onRefresh: _loadLessonProgress,
              color: AppTheme.emerald,
              child: Column(
                children: [
                  if (_isLoading)
                    const LinearProgressIndicator(
                      minHeight: 3,
                      color: AppTheme.emerald,
                      backgroundColor: Colors.transparent,
                    ),
                  _buildErrorBanner(),
                  Expanded(
                    child: ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                      itemCount: _miniGamesCatalog.length + 1,
                      separatorBuilder: (_, __) => const SizedBox(height: 14),
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF0F2D52), Color(0xFF1E3A8A)],
                              ),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    color: AppTheme.gold.withValues(alpha: 0.2),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Center(
                                    child: Text('🌟', style: TextStyle(fontSize: 24)),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'تحدي اليوم المثالي (11 لعبة)',
                                        style: TextStyle(
                                          color: AppTheme.gold,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      SizedBox(height: 2),
                                      Text(
                                        'أنهِ جميع الألعاب الـ 11 اليوم لتحصل على بونص إضافي +100 XP و +50 ج.م!',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          height: 1.35,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        final g = _miniGamesCatalog[index - 1];
                        final bool doneThisSession = _completedGamesToday.contains(g.id);

                        return GestureDetector(
                          onTap: () => _playMiniGame(g),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppTheme.cardBg(context),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: doneThisSession
                                    ? AppTheme.emerald.withValues(alpha: 0.5)
                                    : AppTheme.borderColor(context),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    color: g.color.withValues(alpha: isDark ? 0.24 : 0.12),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Center(
                                    child: Text(g.icon, style: const TextStyle(fontSize: 26)),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        g.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5,
                                          color: AppTheme.titleColor(context),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        g.desc,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.subtitleColor(context),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppTheme.gold.withValues(alpha: 0.18),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              '${g.questions.length} أسئلة · +${g.baseXp} XP',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.bold,
                                                color: isDark ? AppTheme.gold : Colors.amber.shade900,
                                              ),
                                            ),
                                          ),
                                          if (doneThisSession)
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: AppTheme.emerald.withValues(alpha: 0.16),
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: const Text(
                                                'تم اللعب ✅',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: AppTheme.emerald,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton(
                                  onPressed: () => _playMiniGame(g),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.emerald,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  ),
                                  child: const Text('العب 🎮', style: TextStyle(fontSize: 12)),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive step-by-step multi-question quiz sheet backed by backend `services/games.py` answer_key grading.
class _MiniGameQuizSheet extends StatefulWidget {
  final _MiniGameSpec game;
  final void Function(bool passed, Map<String, dynamic> stats) onGameCompleted;

  const _MiniGameQuizSheet({
    required this.game,
    required this.onGameCompleted,
  });

  @override
  State<_MiniGameQuizSheet> createState() => _MiniGameQuizSheetState();
}

class _MiniGameQuizSheetState extends State<_MiniGameQuizSheet> {
  int _currentIndex = 0;
  String? _selectedKeyForCurrent;
  final List<String> _submittedAnswers = [];
  int _localCorrectCount = 0;

  bool _isSubmitting = false;
  bool _showResult = false;
  String? _submitError;

  // Server result fields
  int _xpAwarded = 0;
  double _coinsAwarded = 0.0;
  bool _alreadyRewardedToday = false;
  bool _leveledUp = false;
  int? _newLevel;
  int _perfectDayBonusXp = 0;
  double _perfectDayBonusCoins = 0.0;
  List<Map<String, dynamic>> _newlyUnlockedBadges = [];

  void _resetQuiz() {
    setState(() {
      _currentIndex = 0;
      _selectedKeyForCurrent = null;
      _submittedAnswers.clear();
      _localCorrectCount = 0;
      _isSubmitting = false;
      _showResult = false;
      _submitError = null;
      _xpAwarded = 0;
      _coinsAwarded = 0.0;
      _alreadyRewardedToday = false;
      _leveledUp = false;
      _newLevel = null;
      _perfectDayBonusXp = 0;
      _perfectDayBonusCoins = 0.0;
      _newlyUnlockedBadges = [];
    });
  }

  void _selectOption(String key) {
    if (_selectedKeyForCurrent != null || _isSubmitting) return;
    final currentQ = widget.game.questions[_currentIndex];
    final isCorrect = key == currentQ.correctKey;
    setState(() {
      _selectedKeyForCurrent = key;
      _submittedAnswers.add(key);
      if (isCorrect) _localCorrectCount++;
    });
  }

  Future<void> _advanceOrFinish() async {
    if (_selectedKeyForCurrent == null || _isSubmitting) return;
    if (_currentIndex + 1 < widget.game.questions.length) {
      setState(() {
        _currentIndex++;
        _selectedKeyForCurrent = null;
      });
    } else {
      await _submitToBackend();
    }
  }

  Future<void> _submitToBackend() async {
    final total = widget.game.questions.length;
    setState(() {
      _isSubmitting = true;
      _submitError = null;
    });

    try {
      final res = await ApiClient().post(
        ApiConfig.gamesComplete,
        data: {
          'game_id': widget.game.id,
          'score': _localCorrectCount.toDouble(),
          'total': total.toDouble(),
          'submitted_answers': _submittedAnswers,
        },
      );

      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : <String, dynamic>{};

      final xpAwarded = (data['xp_awarded'] as num?)?.toInt() ?? 0;
      final coinsAwarded = (data['coins_awarded'] as num?)?.toDouble() ?? 0.0;
      final already = data['already_rewarded_today'] == true;
      final leveledUp = data['leveled_up'] == true;
      final newXp = (data['new_xp'] as num?)?.toInt();
      final newLevel = (data['new_level'] as num?)?.toInt();
      final newBalance = (data['new_balance'] as num?)?.toDouble();
      final newStreak = (data['new_streak'] as num?)?.toInt();
      final perfectXp = (data['perfect_day_bonus_xp'] as num?)?.toInt() ?? 0;
      final perfectCoins = (data['perfect_day_bonus_coins'] as num?)?.toDouble() ?? 0.0;
      final rawBadges = (data['newly_unlocked_badges'] as List?) ?? const [];
      final badges = rawBadges
          .whereType<Map>()
          .map((b) => Map<String, dynamic>.from(b))
          .toList();

      final bool passed = xpAwarded > 0 || already || (_localCorrectCount / total) >= 0.6;

      widget.onGameCompleted(passed, {
        'new_xp': newXp,
        'new_level': newLevel,
        'new_streak': newStreak,
        'new_balance': newBalance,
      });

      if (!mounted) return;
      setState(() {
        _xpAwarded = xpAwarded;
        _coinsAwarded = coinsAwarded;
        _alreadyRewardedToday = already;
        _leveledUp = leveledUp;
        _newLevel = newLevel;
        _perfectDayBonusXp = perfectXp;
        _perfectDayBonusCoins = perfectCoins;
        _newlyUnlockedBadges = badges;
        _isSubmitting = false;
        _showResult = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _submitError = ApiErrorHandler.getErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final questions = widget.game.questions;
    final total = questions.length;
    final bool isDark = AppTheme.isDark(context);

    return PopScope(
      canPop: !_isSubmitting,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: _showResult
              ? _buildResultView(context, total, isDark)
              : _buildQuestionView(context, questions[_currentIndex], total, isDark),
        ),
      ),
    );
  }

  Widget _buildQuestionView(
    BuildContext context,
    _QuizQuestion q,
    int total,
    bool isDark,
  ) {
    final bool hasAnswered = _selectedKeyForCurrent != null;
    final bool isLast = _currentIndex + 1 == total;
    final double progress = (_currentIndex + 1) / total;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header: icon, title & close button
        Row(
          children: [
            Text(widget.game.icon, style: const TextStyle(fontSize: 30)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.game.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.titleColor(context),
                    ),
                  ),
                  Text(
                    'سؤال ${_currentIndex + 1} من $total',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.emerald,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: _isSubmitting ? null : () => Navigator.pop(context),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Progress Bar
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 8,
            backgroundColor: AppTheme.borderColor(context),
            valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.emerald),
          ),
        ),
        const SizedBox(height: 18),

        // Question Box
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.scaffoldBg(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.borderColor(context)),
          ),
          child: Text(
            q.question,
            textAlign: TextAlign.start,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              height: 1.5,
              color: AppTheme.titleColor(context),
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Options List
        ...q.options.entries.map((entry) {
          final optKey = entry.key;
          final optText = entry.value;
          final arabicLetter = _optionArabicLetters[optKey] ?? optKey;
          final bool isSelected = _selectedKeyForCurrent == optKey;
          final bool isRightOption = optKey == q.correctKey;

          Color bgColor = AppTheme.cardBg(context);
          Color borderColor = AppTheme.borderColor(context);
          Color badgeBg = AppTheme.navy.withValues(alpha: isDark ? 0.4 : 0.08);
          Color badgeFg = AppTheme.titleColor(context);
          IconData? trailingIcon;
          Color? trailingColor;

          if (hasAnswered) {
            if (isRightOption) {
              bgColor = AppTheme.emerald.withValues(alpha: isDark ? 0.22 : 0.12);
              borderColor = AppTheme.emerald;
              badgeBg = AppTheme.emerald;
              badgeFg = Colors.white;
              trailingIcon = Icons.check_circle_rounded;
              trailingColor = AppTheme.emerald;
            } else if (isSelected) {
              bgColor = AppTheme.coral.withValues(alpha: isDark ? 0.22 : 0.12);
              borderColor = AppTheme.coral;
              badgeBg = AppTheme.coral;
              badgeFg = Colors.white;
              trailingIcon = Icons.cancel_rounded;
              trailingColor = AppTheme.coral;
            }
          }

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: hasAnswered ? null : () => _selectOption(optKey),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: borderColor,
                    width: hasAnswered && (isRightOption || isSelected) ? 2 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: badgeBg,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(
                          arabicLetter,
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                            color: badgeFg,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        optText,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                          color: AppTheme.titleColor(context),
                        ),
                      ),
                    ),
                    if (trailingIcon != null) ...[
                      const SizedBox(width: 8),
                      Icon(trailingIcon, color: trailingColor, size: 22),
                    ],
                  ],
                ),
              ),
            ),
          );
        }),

        // Instant Educational Feedback Tip
        if (hasAnswered) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (_selectedKeyForCurrent == q.correctKey
                      ? AppTheme.emerald
                      : AppTheme.gold)
                  .withValues(alpha: isDark ? 0.18 : 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: (_selectedKeyForCurrent == q.correctKey
                        ? AppTheme.emerald
                        : AppTheme.gold)
                    .withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _selectedKeyForCurrent == q.correctKey ? '🎉' : '💡',
                  style: const TextStyle(fontSize: 18),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _selectedKeyForCurrent == q.correctKey
                            ? 'إجابة ممتازة يا بطل!'
                            : 'معلومة مفيدة لتتذكرها:',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                          color: _selectedKeyForCurrent == q.correctKey
                              ? (isDark ? AppTheme.emerald : AppTheme.emeraldDark)
                              : (isDark ? AppTheme.gold : Colors.amber.shade900),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        q.tip,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.subtitleColor(context),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],

        if (_submitError != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.coral.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _submitError!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.coral,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],

        const SizedBox(height: 16),

        if (_isSubmitting)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: CircularProgressIndicator(color: AppTheme.emerald),
            ),
          )
        else if (_submitError != null)
          ElevatedButton.icon(
            onPressed: _submitToBackend,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('إعادة إرسال النتيجة 🔄'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emerald,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
          )
        else if (hasAnswered)
          ElevatedButton(
            onPressed: _advanceOrFinish,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emerald,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Text(
              isLast ? 'عرض النتيجة والمكافأة 🏆' : 'السؤال التالي ←',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
          ),
      ],
    );
  }

  Widget _buildResultView(BuildContext context, int total, bool isDark) {
    final double ratio = total > 0 ? (_localCorrectCount / total) : 0.0;
    final bool passed = _xpAwarded > 0 || _alreadyRewardedToday || ratio >= 0.6;
    final bool hasPerfectDayBonus = _perfectDayBonusXp > 0 || _perfectDayBonusCoins > 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: (passed ? AppTheme.emerald : AppTheme.coral).withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(passed ? '🏆' : '💪', style: const TextStyle(fontSize: 42)),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          passed ? 'عاش يا بطل! أنهيت التحدي بنجاح 🎉' : 'اقتربت جداً! حاول مرة أخرى 💡',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: AppTheme.titleColor(context),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'نتيجتك: $_localCorrectCount من $total إجابات صحيحة (${(ratio * 100).round()}%)',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.bold,
            color: passed ? AppTheme.emerald : AppTheme.coral,
          ),
        ),
        const SizedBox(height: 18),

        // Earned XP & Coins Row
        if (_xpAwarded > 0 || _coinsAwarded > 0)
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.gold.withValues(alpha: isDark ? 0.18 : 0.15),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.gold.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    children: [
                      const Text('⭐', style: TextStyle(fontSize: 22)),
                      const SizedBox(height: 4),
                      Text(
                        '+$_xpAwarded XP',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                          color: isDark ? AppTheme.gold : Colors.amber.shade900,
                        ),
                      ),
                      const Text('نقاط خبرة', style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.emerald.withValues(alpha: isDark ? 0.18 : 0.12),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.emerald.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    children: [
                      const Text('💰', style: TextStyle(fontSize: 22)),
                      const SizedBox(height: 4),
                      Text(
                        '+${_coinsAwarded.toStringAsFixed(2)} ج.م',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                          color: isDark ? AppTheme.emerald : AppTheme.emeraldDark,
                        ),
                      ),
                      const Text('مكافأة المحفظة', style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                    ],
                  ),
                ),
              ),
            ],
          ),

        if (_alreadyRewardedToday) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.blue.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.blue.withValues(alpha: 0.3)),
            ),
            child: Text(
              '🌟 أحسنت! لقد حصلت على جائزة "${widget.game.title}" اليوم مسبقاً. جرّب لعبة أخرى لجمع بونص اليوم المثالي!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.titleColor(context),
              ),
            ),
          ),
        ],

        if (_leveledUp && _newLevel != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [AppTheme.purple, AppTheme.navyLight]),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              '🚀 مبروك الترقية للمستوى $_newLevel! استمر في التألق!',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
        ],

        if (hasPerfectDayBonus) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFFD97706), Color(0xFFF59E0B)]),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                const Text(
                  '🌟 مبروك بونص اليوم المثالي! 🌟',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'أتممت كل الألعاب اليوم وحصلت على +$_perfectDayBonusXp XP و +${_perfectDayBonusCoins.toStringAsFixed(2)} ج.م إضافية!',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],

        if (_newlyUnlockedBadges.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.scaffoldBg(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.gold.withValues(alpha: 0.6)),
            ),
            child: Column(
              children: [
                Text(
                  '🏅 أوسمة جديدة مفتوحة!',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: AppTheme.titleColor(context),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: _newlyUnlockedBadges.map((b) {
                    final icon = (b['icon'] ?? '🏅').toString();
                    final label = (b['name_ar'] ?? b['name'] ?? 'وسام').toString();
                    return Chip(
                      avatar: Text(icon, style: const TextStyle(fontSize: 16)),
                      label: Text(
                        label,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: AppTheme.titleColor(context),
                        ),
                      ),
                      backgroundColor: AppTheme.cardBg(context),
                      side: BorderSide(color: AppTheme.gold.withValues(alpha: 0.5)),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ],

        if (!passed) ...[
          const SizedBox(height: 12),
          Text(
            'تحتاج الإجابة بشكل صحيح على 60% على الأقل من الأسئلة للفوز بالمكافأة.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppTheme.subtitleColor(context)),
          ),
        ],

        const SizedBox(height: 20),
        Row(
          children: [
            if (!passed) ...[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _resetQuiz,
                  icon: const Icon(Icons.replay_rounded, size: 18),
                  label: const Text('حاول مجدداً'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.emerald,
                    side: const BorderSide(color: AppTheme.emerald),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.emerald,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text(
                  passed ? 'رائع! إغلاق 🎉' : 'إغلاق',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
