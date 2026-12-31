import 'package:dream_force/features/auth/domain/legal_content.dart';

const proTermsDocument = <LegalLanguage, LegalDocument>{
  LegalLanguage.english: LegalDocument(
    title: 'Terms and Conditions',
    updated: 'Dream Force Pro · Android',
    paragraphs: [
      'Dream Force Pro helps you plan activities, run focus sessions and review your time on this device.',
      'You choose each activity and its duration. The app schedules focus and rest phases automatically. A phase cannot be skipped or finished early.',
      'Weekly plan entries repeat until you edit them. Skipping one occurrence does not remove the weekly entry.',
      'Notifications and screen-time access depend on Android permissions and device settings. Timing and usage totals are estimates.',
      'Your data stays on this device unless you choose to export a backup. Keep your backup password safe. Uninstalling the app removes its local data.',
    ],
  ),
  LegalLanguage.bangla: LegalDocument(
    title: 'শর্তাবলি',
    updated: 'ড্রিম ফোর্স প্রো · অ্যান্ড্রয়েড',
    paragraphs: [
      'Dream Force Pro এই ডিভাইসে কাজের পরিকল্পনা, মনোযোগের সেশন এবং সময়ের পর্যালোচনা করতে সাহায্য করে।',
      'আপনি কাজ ও সময় নির্বাচন করেন। অ্যাপ স্বয়ংক্রিয়ভাবে মনোযোগ ও বিশ্রামের ধাপ নির্ধারণ করে। কোনো ধাপ এড়ানো বা আগে শেষ করা যায় না।',
      'সাপ্তাহিক পরিকল্পনা পরিবর্তন না করা পর্যন্ত পুনরাবৃত্তি হয়। একবারের কাজ এড়ালে সাপ্তাহিক পরিকল্পনা মুছে যায় না।',
      'নোটিফিকেশন ও স্ক্রিন টাইম Android-এর অনুমতি ও সেটিংসের ওপর নির্ভর করে। সময় ও ব্যবহারের হিসাব আনুমানিক।',
      'আপনি ব্যাকআপ রপ্তানি না করলে তথ্য এই ডিভাইসেই থাকে। ব্যাকআপের পাসওয়ার্ড নিরাপদে রাখুন। অ্যাপ আনইনস্টল করলে স্থানীয় তথ্য মুছে যায়।',
    ],
  ),
};

const proPrivacyDocument = <LegalLanguage, LegalDocument>{
  LegalLanguage.english: LegalDocument(
    title: 'Privacy Policy',
    updated: 'Dream Force Pro · Android',
    paragraphs: [
      'Dream Force Pro does not require an account or send your app data to a Dream Force server.',
      'Your profile, activities, plans, reviews, session history and observed app usage are stored locally. Record contents are encrypted with a key kept in Android secure storage.',
      'If you allow Usage Access, the app reads Android usage summaries and saves observed usage on this device. Saved history can remain after another app is uninstalled.',
      'You can delete local history from Profile. Uninstalling Dream Force Pro removes its local storage.',
      'Optional backups are encrypted with the password you choose. The Android file picker lets you choose where to save the file, including any storage provider you select. Dream Force cannot recover the password.',
    ],
  ),
  LegalLanguage.bangla: LegalDocument(
    title: 'গোপনীয়তা নীতি',
    updated: 'ড্রিম ফোর্স প্রো · অ্যান্ড্রয়েড',
    paragraphs: [
      'Dream Force Pro ব্যবহার করতে অ্যাকাউন্ট লাগে না এবং এটি আপনার অ্যাপের তথ্য Dream Force সার্ভারে পাঠায় না।',
      'প্রোফাইল, কাজ, পরিকল্পনা, পর্যালোচনা, সেশনের ইতিহাস ও পর্যবেক্ষণ করা অ্যাপ ব্যবহারের তথ্য ডিভাইসে থাকে। তথ্য এনক্রিপ্ট করা হয় এবং চাবি Android-এর নিরাপদ স্টোরেজে রাখা হয়।',
      'Usage Access অনুমতি দিলে অ্যাপ Android-এর ব্যবহারের সারাংশ পড়ে এবং ডিভাইসে সংরক্ষণ করে। অন্য অ্যাপ আনইনস্টল করলেও সংরক্ষিত ইতিহাস থাকতে পারে।',
      'Profile থেকে স্থানীয় ইতিহাস মুছতে পারেন। Dream Force Pro আনইনস্টল করলে এর স্থানীয় স্টোরেজ মুছে যায়।',
      'ঐচ্ছিক ব্যাকআপ আপনার পাসওয়ার্ড দিয়ে এনক্রিপ্ট করা হয়। Android ফাইল পিকার থেকে ফাইল রাখার স্থান বেছে নিতে পারেন। Dream Force পাসওয়ার্ড উদ্ধার করতে পারে না।',
    ],
  ),
};
