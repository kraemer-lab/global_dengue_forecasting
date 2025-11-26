#!/bin/bash

dir="$(mktemp -d -t geoglue-XXXXX)"
pushd "$dir" > /dev/null
  wget https://geoftp.ibge.gov.br/organizacao_do_territorio/malhas_territoriais/malhas_municipais/municipio_2023/Brasil/BR_Municipios_2023.zip
  unzip BR_Municipios_2023.zip > /dev/null
  rm BR_Municipios_2023.zip
popd > /dev/null
mv $dir/BR_Municipios_2023.* data/geometry
ls data/geometry/BR_Municipios_2023*
