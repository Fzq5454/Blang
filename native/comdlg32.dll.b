!~
~  native/comdlg32.dll.b: the comdlg32.dll functions blang code may call.
~
~  A linked DLL is described to the compiler by meta/comdlg32.dll.bmeta, and
~  that file is generated from this one with `blang.exe native/comdlg32.dll.b -m`.
~  The name has to end in `.b` after the DLL name because -m strips only the
~  last extension, so `comdlg32.dll.b` is what produces `meta/comdlg32.dll.bmeta`.
~
~  Every line below is a `stub`: a signature and nothing else. -m writes the
~  signatures into the .r even though a stub has no body, so this file declares
~  what the DLL exports while carrying no code of its own. Compiling it as
~  ordinary source reports an undefined reference instead of quietly handing
~  out functions that return 0.
~
~  The names are the exports of the DLL itself (C:\Windows\System32\comdlg32.dll),
~  matched against the prototypes windows.h and the headers it includes declare:
~  gen_sysdlls.cpp lists the exports, gen_names.exe keeps the ones with a
~  prototype, sigdump2.cpp resolves the type C++ sees, gen_dll.cpp writes this
~  file. A name the headers do not declare is left out rather than guessed.
~!

!!! ---- generated from the Windows headers below this line ----
!!!
!!! One declaration per comdlg32.dll export that the headers declare. The
!!! signature is the one gcc resolved out of windows.h and the headers
!!! around it (sigdump.c, sigdump2.cpp, gen_dll.cpp regenerate this
!!! section); the parameter names are the ones the headers write, and a
!!! parameter they leave unnamed is a1, a2 and so on.
!!!
!!! Every line is a `stub`: a signature with no implementation. -m writes
!!! .bmeta from the FUNC lines of the .r, and in that mode a stub writes its
!!! signature, so this file declares what the DLL exports without carrying
!!! any code of its own.
!!!
!!! Types: a pointer to char is str (a byte buffer is @char), a pointer to a
!!! 32-bit integer is @int, a pointer to a 64-bit one is @longlong, a pointer
!!! to a double is @float, a function pointer is @func, and every other
!!! pointer (handles, structures, short, float, wchar_t) is @void. A 64-bit
!!! integer passed by value is longlong. A struct that is passed or returned
!!! by value has no blang equivalent and is left out: those names are listed
!!! at the end of this section.
!!!
!!! 21 declarations here, 0 kept from the hand-checked list above, 0 names
!!! have no prototype in these headers and are listed as comments below.
!!!

stub int ChooseColorA -> @void a1;
stub int ChooseColorW -> @void a1;
stub int ChooseFontA -> @void a1;
stub int ChooseFontW -> @void a1;
stub utype int CommDlgExtendedError;
stub @void FindTextA -> @void a1;
stub @void FindTextW -> @void a1;
stub int GetFileTitleA -> str a1, str a2, utype int a3;
stub int GetFileTitleW -> @void a1, @void a2, utype int a3;
stub int GetOpenFileNameA -> @void a1;
stub int GetOpenFileNameW -> @void a1;
stub int GetSaveFileNameA -> @void a1;
stub int GetSaveFileNameW -> @void a1;
stub int PageSetupDlgA -> @void a1;
stub int PageSetupDlgW -> @void a1;
stub int PrintDlgA -> @void a1;
stub int PrintDlgExA -> @void a1;
stub int PrintDlgExW -> @void a1;
stub int PrintDlgW -> @void a1;
stub @void ReplaceTextA -> @void a1;
stub @void ReplaceTextW -> @void a1;
