# Shared Basalt model metadata and default selection.
# `architecture` selects the compiled engine; other fields drive the router and CLI.
{
  defaultModel = "mistral5";

  models = {
    inkling2 = {
      architecture = "inkling2";
      repo = "jesdga/Inkling-2-Mini-Basalt";
      file = "Inkling-2-Mini-NVFP4-MX8.basalt";
      kv = "fp8";
      context = 1048576;
      size = "19.6 GB";
      about = "Inkling 2 Mini, images, no video";
    };
    qwen4 = {
      architecture = "qwen4exp";
      repo = "jesdga/Qwen4-35B-A3B-Basalt";
      file = "Qwen4-35B-A3B-NVFP4.basalt";
      kv = "int8";
      context = 1048576;
      size = "34.4 GB";
      about = "Qwen4-35B-A3B, images and video";
    };
    museglimmer = {
      architecture = "museglimmer";
      repo = "jesdga/Muse-Glimmer-1.5-Basalt";
      file = "Muse-Glimmer-1.5-30B-NVFP4.basalt";
      kv = "int8";
      context = 1048576;
      size = "19.3 GB";
      about = "Muse Glimmer 1.5, dense, images and video";
    };
    flashnext = {
      architecture = "qwen4exp";
      repo = "jesdga/Qwen3.8-Flash-Next-Basalt";
      file = "Qwen3.8-FN-NVFP4-DQ6_K.basalt";
      kv = "int8";
      context = 262144;
      size = "131.7 GB";
      about = "Qwen3.8-Flash-Next, images and video";
    };
    deepseek = {
      architecture = "deepseek41";
      repo = "jesdga/DeepSeek-V4.1-Flash-1017-Basalt";
      file = "DeepSeek-V4.1-Flash-1017-UD-IQ1_M.basalt";
      kv = "fp8";
      context = 1048576;
      size = "260 GB";
      about = "DeepSeek-V4.1-Flash, images, no video";
    };
    mistral5 = {
      architecture = "mistral5";
      repo = "jesdga/Mistral-5-Nano-Basalt";
      file = "Mistral-5-Nano-Preview-MXFP4.basalt";
      kv = "fp8";
      context = 1048576;
      size = "59.2 GB";
      about = "Mistral 5 Nano Preview, text and images, MTP drafter";
    };
  };
}
