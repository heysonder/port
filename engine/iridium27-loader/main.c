/* Stands in while Xcode builds wine.app: the build's last step puts Wine's own loader in its place
   (build/iridium27/loader-input/wine, staged by scripts/dev/iridium27.sh loader-input). */
int main(void) { return 1; }
