// Copied word for word from the landing site pages /terms and /privacy.
// When this text changes, publish a new terms version in the API contract and
// in DreamForceAuthApi.termsAcceptedVersion so people are asked again.

enum LegalLanguage { english, bangla }

class LegalDocument {
  const LegalDocument({
    required this.title,
    required this.updated,
    required this.paragraphs,
  });

  final String title;
  final String updated;
  final List<String> paragraphs;
}

const termsDocument = <LegalLanguage, LegalDocument>{
  LegalLanguage.english: LegalDocument(
    title: 'Terms & Conditions',
    updated: 'Dream Force on Google Play · com.dreamforce.dream_force · Last updated 21 November 2026',
    paragraphs: [
      'These terms apply when you install Dream Force from Google Play or use an account with the app.',
      'You sign in with Google. Dream Force does not collect or store your Google password.',
      'You choose the activity and the total duration. The app builds the focus and rest schedule, about five-sixths focus and one-sixth rest. A phase cannot be skipped or finished early.',
      'Skipping one planned occurrence does not delete the weekly plan. The activity can return on a later week.',
      'Reminders and finish sounds depend on your device. Dream Force does not promise that a notification will arrive at the exact second.',
      'Android screen time is shown only after you allow usage access. It is a device estimate. Other apps’ screen time is not available on iPhone.',
      'You can delete your account from Profile. The account deletion page lists the steps and what is removed.',
      'What the account stores is described in the Privacy Policy.',
    ],
  ),
  LegalLanguage.bangla: LegalDocument(
    title: 'শর্তাবলি',
    updated: 'গুগল প্লে-তে ড্রিম ফোর্স · com.dreamforce.dream_force · সর্বশেষ হালনাগাদ ২১ নভেম্বর ২০২৬',
    paragraphs: [
      'গুগল প্লে থেকে ড্রিম ফোর্স ইনস্টল করলে, বা অ্যাপের সাথে একটি অ্যাকাউন্ট ব্যবহার করলে, এই শর্ত প্রযোজ্য।',
      'আপনি গুগল দিয়ে সাইন-ইন করেন। ড্রিম ফোর্স আপনার গুগল পাসওয়ার্ড সংগ্রহ বা রাখে না।',
      'আপনি কাজ আর মোট সময় বেছে নেন। অ্যাপ মনোযোগ ও বিশ্রামের সময়সূচি বানায়, প্রায় ছয় ভাগের পাঁচ ভাগ মনোযোগ আর এক ভাগ বিশ্রাম। একটি ধাপ এড়িয়ে যাওয়া বা আগে শেষ করা যায় না।',
      'একটি পরিকল্পিত কাজ এড়িয়ে গেলে সাপ্তাহিক পরিকল্পনা মুছে যায় না। কাজটি পরের সপ্তাহে ফিরতে পারে।',
      'রিমাইন্ডার ও শেষের শব্দ আপনার ডিভাইসের উপর নির্ভর করে। নোটিফিকেশন ঠিক সেকেন্ডে পৌঁছাবে, এমন প্রতিশ্রুতি ড্রিম ফোর্স দেয় না।',
      'অ্যান্ড্রয়েড স্ক্রিন টাইম ব্যবহারের অনুমতির পরে দেখায়। এটি ডিভাইসের একটি আনুমানিক হিসাব। আইফোনে অন্য অ্যাপের স্ক্রিন টাইম পাওয়া যায় না।',
      'প্রোফাইল থেকে অ্যাকাউন্ট মুছে ফেলা যায়। ধাপ এবং কী সরে যায়, তা অ্যাকাউন্ট মুছে ফেলা পাতায় আছে।',
      'অ্যাকাউন্ট কী রাখে, তা গোপনীয়তা নীতিতে লেখা আছে।',
    ],
  ),
};

const privacyDocument = <LegalLanguage, LegalDocument>{
  LegalLanguage.english: LegalDocument(
    title: 'Privacy Policy',
    updated: 'Dream Force on Google Play · com.dreamforce.dream_force · Last updated 21 November 2026',
    paragraphs: [
      'This policy covers the Dream Force Android app on Google Play and the account you use with it. Dream Force is operated from Bangladesh.',
      'You sign in with Google. Dream Force receives the name, email address, and account id that Google shares for sign-in. Dream Force does not receive or store your Google password.',
      'The app stores the plans, activities, session times, and skips you create, and the daily review you write. Review text stays on your account. It is not placed on notifications or the lock screen.',
      'Profile details you choose to add — gender, date of birth, city, and profession — stay private to your account. Country is Bangladesh and the time zone is Asia/Dhaka.',
      'If you allow Android usage access, Dream Force keeps that day’s screen-time total for your account. It does not upload a timeline of what was on your screen. Other apps’ screen time is not available on iPhone.',
      'This information is used to show your plan, run the focus and rest timer, schedule a reminder for a planned time, and show insights. Dream Force does not sell it.',
      'Reminders and finish sounds are handled on your device. Whether they appear depends on the device settings.',
      'You can delete your account from Profile in the app. The steps, and what is removed, are on the account deletion page.',
    ],
  ),
  LegalLanguage.bangla: LegalDocument(
    title: 'গোপনীয়তা নীতি',
    updated: 'গুগল প্লে-তে ড্রিম ফোর্স · com.dreamforce.dream_force · সর্বশেষ হালনাগাদ ২১ নভেম্বর ২০২৬',
    paragraphs: [
      'এই নীতি গুগল প্লে-র ড্রিম ফোর্স অ্যান্ড্রয়েড অ্যাপ এবং সেই অ্যাকাউন্টের জন্য, যেটি দিয়ে আপনি অ্যাপ ব্যবহার করেন। ড্রিম ফোর্স বাংলাদেশ থেকে চালানো হয়।',
      'আপনি গুগল দিয়ে সাইন-ইন করেন। সাইন-ইনের জন্য গুগল যে নাম, ইমেইল ও অ্যাকাউন্ট আইডি দেয়, ড্রিম ফোর্স তা পায়। আপনার গুগল পাসওয়ার্ড ড্রিম ফোর্স পায় না এবং রাখে না।',
      'আপনার তৈরি পরিকল্পনা, কাজ, সেশনের সময়, এড়িয়ে যাওয়া, এবং দিনের রিভিউ অ্যাপ রাখে। রিভিউর লেখা আপনার অ্যাকাউন্টে থাকে। নোটিফিকেশন বা লক স্ক্রিনে যায় না।',
      'আপনি যে প্রোফাইলের তথ্য যোগ করেন — লিঙ্গ, জন্মতারিখ, শহর ও পেশা — তা আপনার অ্যাকাউন্টেই থাকে। দেশ বাংলাদেশ এবং সময় অঞ্চল Asia/Dhaka।',
      'অ্যান্ড্রয়েড ব্যবহারের অনুমতি দিলে ড্রিম ফোর্স সেই দিনের স্ক্রিন-টাইম মোট আপনার অ্যাকাউন্টে রাখে। স্ক্রিনে কী ছিল তার সময়রেখা আপলোড করে না। আইফোনে অন্য অ্যাপের স্ক্রিন টাইম পাওয়া যায় না।',
      'এই তথ্য আপনার পরিকল্পনা দেখাতে, মনোযোগ ও বিশ্রামের টাইমার চালাতে, পরিকল্পিত সময়ের রিমাইন্ডার দিতে, এবং ইনসাইট দেখাতে ব্যবহৃত হয়। ড্রিম ফোর্স এটি বিক্রি করে না।',
      'রিমাইন্ডার ও শেষের শব্দ আপনার ডিভাইসে চলে। সেগুলো আসবে কি না, তা ডিভাইসের সেটিংসের উপর নির্ভর করে।',
      'অ্যাপের প্রোফাইল থেকে অ্যাকাউন্ট মুছে ফেলা যায়। ধাপগুলো এবং কী সরে যায়, তা অ্যাকাউন্ট মুছে ফেলা পাতায় আছে।',
    ],
  ),
};
